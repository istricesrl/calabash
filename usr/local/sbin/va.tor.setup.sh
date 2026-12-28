#!/bin/bash

# NOTA
# prepara la macchina per far passare tutto il traffico da Tor, come nelle
# puntate di The Linux Nerd su Tor; non tocca il firewall, quello lo accende
# va.tor.start.sh
#
# 1. installa i pacchetti ( tor, torsocks, nyx e gli strumenti per i controlli )
# 2. scrive in /etc/tor/torrc le porte del proxy trasparente, fra due segni
# 3. controlla la configurazione, abilita e riavvia il demone
#
# uso:
#
#   va.tor.setup.sh             installa e configura
#   va.tor.setup.sh ripristina  toglie da torrc il blocco messo dallo script,
#                               i pacchetti restano installati
#
# NOTA
# prima di ogni modifica torrc viene copiato in /var/backups/torrc.va.tor;
# rilanciare lo script riscrive il blocco, non lo raddoppia

TORRC="/etc/tor/torrc"
COPIA="/var/backups/torrc.va.tor"
INIZIO="# va.tor inizio"
FINE="# va.tor fine"
PACCHETTI="tor torsocks nyx curl dnsutils iproute2 iptables tcpdump"

if [ "$(id -u)" -ne 0 ]; then
    echo "servono i permessi di root"
    exit 1
fi

# col firewall acceso tor non si tocca: la macchina resterebbe senza rete
if iptables -S VA_TOR >/dev/null 2>&1; then
    echo "il firewall di va.tor è acceso, prima lancia va.tor.stop.sh"
    exit 1
fi

# rimette torrc com'era prima di questa esecuzione
annulla() {
    echo "$1: rimetto $TORRC com'era"
    cat "$COPIA" > "$TORRC"
    exit 1
}

# toglie da torrc il blocco dello script
togli_blocco() {
    if grep -qxF "$INIZIO" "$TORRC" && ! grep -qxF "$FINE" "$TORRC"; then
        echo "in $TORRC c'è \"$INIZIO\" ma non \"$FINE\": sistemalo a mano"
        exit 1
    fi
    cp "$TORRC" "$COPIA" || exit 1
    sed -i "/^${INIZIO}\$/,/^${FINE}\$/d" "$TORRC"
}

# ripristino di torrc
if [ "$1" = "ripristina" ]; then
    [ -f "$TORRC" ] || { echo "$TORRC non c'è, niente da ripristinare"; exit 0; }
    togli_blocco
    systemctl restart tor
    echo "tolto il blocco di va.tor da $TORRC ( copia in $COPIA )"
    exit 0
fi

# 1. pacchetti
echo "1. installo $PACCHETTI"
apt-get update -qq
apt-get install -y -qq $PACCHETTI || exit 1

# 2. torrc
togli_blocco
if grep -qiE '^[[:space:]]*(TransPort|DNSPort)[[:space:]]' "$TORRC"; then
    grep -niE '^[[:space:]]*(TransPort|DNSPort)[[:space:]]' "$TORRC"
    annulla "TransPort o DNSPort sono già impostate a mano"
fi
cat >> "$TORRC" <<BLOCCO
$INIZIO
VirtualAddrNetworkIPv4 10.192.0.0/10
AutomapHostsOnResolve 1
TransPort 127.0.0.1:9040
DNSPort 127.0.0.1:5353
$FINE
BLOCCO
echo "2. porte del proxy trasparente scritte in $TORRC ( copia in $COPIA )"

# 3. controllo e riavvio
tor --defaults-torrc /usr/share/tor/tor-service-defaults-torrc -f "$TORRC" --verify-config >/dev/null \
    || annulla "tor non accetta la configurazione"
systemctl enable -q tor
systemctl restart tor || exit 1
echo "3. tor configurato e riavviato"
echo "tor: per far passare tutto da Tor va.tor.start.sh, per controllare va.tor.test.sh"
