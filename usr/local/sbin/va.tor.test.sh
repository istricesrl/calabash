#!/bin/bash

# NOTA
# controlla se tutto il traffico di questa macchina passa davvero da Tor; i
# controlli sono otto, gli stessi della puntata di The Linux Nerd "Tutto il
# sistema dentro Tor":
#
# 1. il demone è acceso e il proxy SOCKS ascolta
# 2. passando dal proxy si esce da un nodo di Tor
# 3. IPv4: un programma qualsiasi, senza proxy, non esce col vero indirizzo
# 4. IPv6: non esce, o esce da Tor
# 5. DNS: le domande non escono col vero indirizzo
# 6. UDP: Tor porta solo TCP, quindi non deve uscire
# 7. solo tor ha connessioni aperte verso l'esterno
# 8. le regole di va.tor.start.sh sono al loro posto
#
# uso:
#
#   va.tor.test.sh
#
# NOTA
# da utente normale funziona, ma non vede i processi degli altri utenti e il
# firewall: conviene lanciarlo da root
#
# NOTA
# lo script esce con il numero di controlli falliti, quindi 0 vuol dire tutto ok;
# guarda la rete, non il comportamento: chi entra col proprio nome in un sito si
# fa riconoscere anche attraverso Tor

SOCKS="127.0.0.1:9050"
CATENA="VA_TOR"
ERRORI=0

errore() {
    echo "$*"
    ERRORI=$((ERRORI+1))
}

pertor() {
    curl -s -m 60 -x "socks5h://$SOCKS" "$@"
}

# 1. il demone; se è spento gli altri controlli non hanno senso
if ! ss -tlnH | grep -q "$SOCKS "; then
    echo "1. TOR SPENTO: niente in ascolto su $SOCKS, prima lancia va.tor.start.sh"
    exit 1
fi
echo "1. tor: acceso, il proxy SOCKS ascolta su $SOCKS"

# 2. passando da Tor
TOR=$(pertor https://check.torproject.org/api/ip)
if ! echo "$TOR" | grep -q '"IsTor":true'; then
    echo "2. TOR NON COLLEGATO: nemmeno dal proxy si esce da Tor"
    exit 1
fi
echo "2. dal proxy: si esce da Tor come $(echo "$TOR" | grep -oP '"IP":"\K[^"]*')"

# l'elenco dei nodi di uscita serve a riconoscere un indirizzo di Tor
ELENCO=$(pertor https://check.torproject.org/torbulkexitlist)
ditor() {
    [ -n "$1" ] && grep -qxF "$1" <<< "$ELENCO"
}

# 3. IPv4 senza proxy
IP4=$(curl -4 -s -m 30 https://check.torproject.org/api/ip)
if [ -z "$IP4" ]; then
    echo "3. ipv4: senza proxy non si esce"
elif echo "$IP4" | grep -q '"IsTor":true'; then
    echo "3. ipv4: anche senza proxy si esce da Tor"
else
    errore "3. IPV4 IN CHIARO: senza proxy si esce come $(echo "$IP4" | grep -oP '"IP":"\K[^"]*')"
fi

# 4. IPv6
IP6=$(curl -6 -s -m 15 https://api6.ipify.org)
if [ -z "$IP6" ]; then
    echo "4. ipv6: non esce"
elif ditor "$IP6"; then
    echo "4. ipv6: esce da Tor"
else
    errore "4. IPV6 IN CHIARO: si esce come $IP6"
fi

# 5. DNS: ns1.google.com risponde con l'indirizzo di chi gli fa la domanda; se la
# domanda la prende la DNSPort di Tor, che non tratta i record TXT, non torna un
# indirizzo
CHI=$(dig +short +time=5 +tries=1 TXT o-o.myaddr.l.google.com @ns1.google.com 2>/dev/null \
    | tr -d '"' | grep -E '^[0-9a-f.:]+$' | head -1)
if [ -z "$CHI" ]; then
    echo "5. dns: le domande dirette non escono"
elif ditor "$CHI"; then
    echo "5. dns: le domande escono da Tor"
else
    errore "5. DNS LEAK: le domande escono col tuo indirizzo, $CHI"
fi

# 6. UDP: OpenDNS risponde anche sulla porta 443, che il firewall non gira a Tor
# ( la 53 sì, quindi lì una risposta non dimostrerebbe niente )
if dig +short +time=3 +tries=1 -p 443 example.com @208.67.222.222 2>/dev/null | grep -qE '^[0-9.]+$'; then
    errore "6. UDP IN CHIARO: una domanda sulla porta 443 UDP esce e torna"
else
    echo "6. udp: non esce"
fi

# 7. connessioni aperte verso l'esterno da programmi diversi da tor
ALTRI=$(ss -tunpH state established 2>/dev/null \
    | awk '$5 !~ /^(127\.|\[::1\]|\[::ffff:127\.)/' | grep -v '"tor"')
if [ -z "$ALTRI" ]; then
    echo "7. connessioni: solo tor parla con l'esterno"
else
    errore "7. CONNESSIONI FUORI DA TOR:"
    echo "$ALTRI" | awk '{
        p = $6
        if (p == "") p = "processo non visibile"
        else { sub(/^users:\(\("/, "", p); sub(/".*/, "", p) }
        n[p]++; ip[p] = $5
    } END { for (p in n) printf "   %s: %d, per esempio verso %s\n", p, n[p], ip[p] }'
fi

# 8. il firewall
if [ "$(id -u)" -ne 0 ]; then
    echo "8. firewall: si controlla solo da root"
elif iptables -C OUTPUT -j "$CATENA" 2>/dev/null && iptables -t nat -C OUTPUT -j "$CATENA" 2>/dev/null; then
    echo "8. firewall: le regole di va.tor.start.sh sono al loro posto"
else
    errore "8. FIREWALL SPENTO: passa da Tor solo chi usa torsocks o il proxy $SOCKS"
fi

# esito
if [ $ERRORI -eq 0 ]; then
    echo "tor: tutti i controlli superati"
else
    echo "tor: $ERRORI controlli falliti"
fi
exit $ERRORI
