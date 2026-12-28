#!/bin/bash

# NOTA
# fa passare da Tor tutto il traffico della macchina ( proxy trasparente ), con
# le regole della puntata di The Linux Nerd "Tutto il sistema dentro Tor":
#
# 1. accende tor e aspetta che sia collegato
# 2. spegne IPv6 e lo blocca anche con ip6tables
# 3. filter: esce solo il demone, il resto si registra nel log e si rifiuta
# 4. nat: il DNS va alla DNSPort di Tor, il TCP alla TransPort
#
# uso:
#
#   va.tor.start.sh         accende
#   va.tor.start.sh forza   accende anche se ci sono sessioni ssh aperte
#
# NOTA
# le regole stanno in catene proprie ( VA_TOR ), quindi quelle che c'erano già
# non si toccano e va.tor.stop.sh toglie solo le sue; al riavvio della macchina
# spariscono, e va rilanciato lo script
#
# NOTA
# vale per il traffico di questa macchina ( OUTPUT ): quello dei container o
# delle macchine per cui fa da router passa da FORWARD, e qui non è coperto
#
# NOTA
# finché è acceso la rete locale non si raggiunge, e le connessioni in ingresso,
# ssh compreso, si interrompono: per questo su un server lo script si ferma

STATO="/run/va.tor"
CATENA="VA_TOR"
UTENTE="debian-tor"
TRANSPORT="9040"
DNSPORT="5353"
ATTESA="90"

if [ "$(id -u)" -ne 0 ]; then
    echo "servono i permessi di root"
    exit 1
fi

if iptables -S "$CATENA" >/dev/null 2>&1; then
    echo "tor: il firewall è già acceso ( per rifarlo, prima va.tor.stop.sh )"
    exit 0
fi

if ! id "$UTENTE" >/dev/null 2>&1; then
    echo "manca l'utente $UTENTE: prima lancia va.tor.setup.sh"
    exit 1
fi

# una sessione ssh si interromperebbe, e non si rientra più
SSH=$(ss -tnpH state established 2>/dev/null | grep '"sshd')
if [ -n "$SSH" ] && [ "$1" != "forza" ]; then
    echo "ci sono sessioni ssh aperte verso questa macchina, che si interromperebbero"
    echo "se hai un altro modo di entrare: $0 forza"
    exit 1
fi

# se qualcosa va storto si torna indietro, per non lasciare il lavoro a metà
annulla() {
    echo "ERRORE: $1, annullo tutto"
    "$(dirname "$0")/va.tor.stop.sh"
    exit 1
}

# 1. il demone; se lo accende lo script, lo spegnerà va.tor.stop.sh
mkdir -p "$STATO"
if ! systemctl is-active -q tor@default; then
    touch "$STATO/acceso"
    systemctl start tor || annulla "tor non parte"
fi
echo "1. tor: aspetto che sia collegato, al massimo $ATTESA secondi"
COLLEGATO=""
FINO=$((SECONDS+ATTESA))
while [ $SECONDS -lt $FINO ]; do
    if curl -s -m 15 -x socks5h://127.0.0.1:9050 https://check.torproject.org/api/ip | grep -q '"IsTor":true'; then
        COLLEGATO="si"
        break
    fi
    sleep 2
done
[ -n "$COLLEGATO" ] || annulla "tor non si collega"
ss -tlnH | grep -q "127.0.0.1:$TRANSPORT " || annulla "tor non ascolta sulla TransPort $TRANSPORT, lancia va.tor.setup.sh"
ss -ulnH | grep -q "127.0.0.1:$DNSPORT " || annulla "tor non ascolta sulla DNSPort $DNSPORT, lancia va.tor.setup.sh"

# 2. IPv6; i valori di prima si salvano, scheda per scheda
if [ -d /proc/sys/net/ipv6/conf ]; then
    for F in /proc/sys/net/ipv6/conf/*/disable_ipv6; do
        echo "$F $(cat "$F")"
    done > "$STATO/ipv6"
    sysctl -q -w net.ipv6.conf.all.disable_ipv6=1 || annulla "IPv6 non si spegne"
    sysctl -q -w net.ipv6.conf.default.disable_ipv6=1 || annulla "IPv6 non si spegne"
    { ip6tables -N "$CATENA" \
        && ip6tables -A "$CATENA" -o lo -j ACCEPT \
        && ip6tables -A "$CATENA" -j REJECT \
        && ip6tables -I OUTPUT 1 -j "$CATENA"; } || annulla "ip6tables non accetta le regole"
    echo "2. ipv6: spento e bloccato"
else
    echo "2. ipv6: non c'è nel kernel, niente da bloccare"
fi

# 3. filter; la catena si aggancia a OUTPUT per ultima, quando è completa
{ iptables -N "$CATENA" \
    && iptables -A "$CATENA" -o lo -j ACCEPT \
    && iptables -A "$CATENA" -d 127.0.0.0/8 -j ACCEPT \
    && iptables -A "$CATENA" -m owner --uid-owner "$UTENTE" -j ACCEPT \
    && iptables -A "$CATENA" -j LOG --log-prefix "FUORI-TOR: " --log-uid \
    && iptables -A "$CATENA" -j REJECT \
    && iptables -I OUTPUT 1 -j "$CATENA"; } || annulla "iptables non accetta le regole di filter"
echo "3. filter: esce solo $UTENTE"

# 4. nat
{ iptables -t nat -N "$CATENA" \
    && iptables -t nat -A "$CATENA" -m owner --uid-owner "$UTENTE" -j RETURN \
    && iptables -t nat -A "$CATENA" -p udp --dport 53 -j REDIRECT --to-ports "$DNSPORT" \
    && iptables -t nat -A "$CATENA" -d 127.0.0.0/8 -j RETURN \
    && iptables -t nat -A "$CATENA" -p tcp --syn -j REDIRECT --to-ports "$TRANSPORT" \
    && iptables -t nat -I OUTPUT 1 -j "$CATENA"; } || annulla "iptables non accetta le regole di nat"
echo "4. nat: DNS e TCP girati a Tor"

echo "tor: tutto il traffico passa da Tor, controlla con va.tor.test.sh"
echo "chi prova a uscire si vede con: journalctl -k | grep FUORI-TOR"
