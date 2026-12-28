#!/bin/bash

# NOTA
# spegne quello che ha acceso va.tor.start.sh: toglie le regole dalle catene
# VA_TOR, rimette IPv6 com'era e ferma tor, ma solo se era stato lo start ad
# accenderlo; le altre regole del firewall non si toccano
#
# uso:
#
#   va.tor.stop.sh
#
# NOTA
# da questo momento i programmi escono di nuovo col vero indirizzo IP, anche
# quelli rimasti aperti: prima di lanciarlo conviene chiuderli

STATO="/run/va.tor"
CATENA="VA_TOR"
ERRORI=0

if [ "$(id -u)" -ne 0 ]; then
    echo "servono i permessi di root"
    exit 1
fi

# toglie la catena da una tabella, se c'è: $1 comando, $2 tabella
togli() {
    "$1" -t "$2" -S "$CATENA" >/dev/null 2>&1 || return 0
    while "$1" -t "$2" -D OUTPUT -j "$CATENA" 2>/dev/null; do :; done
    "$1" -t "$2" -F "$CATENA" && "$1" -t "$2" -X "$CATENA" && return 0
    echo "ERRORE: non riesco a togliere $CATENA da $1, tabella $2"
    ERRORI=$((ERRORI+1))
}

# prima la nat, poi la filter: finché resta la filter non esce niente in chiaro
togli iptables nat
togli iptables filter
togli ip6tables filter
echo "1. firewall: regole di va.tor tolte"

# IPv6 com'era; "all" cambia tutte le schede, quindi va per primo
if [ -f "$STATO/ipv6" ]; then
    { grep '/all/' "$STATO/ipv6"; grep -v '/all/' "$STATO/ipv6"; } | while read -r F VALORE; do
        [ -e "$F" ] && echo "$VALORE" > "$F"
    done
    rm -f "$STATO/ipv6"
    echo "2. ipv6: rimesso com'era"
else
    echo "2. ipv6: niente da ripristinare"
fi

# tor
if [ -f "$STATO/acceso" ]; then
    systemctl stop tor
    rm -f "$STATO/acceso"
    echo "3. tor: spento"
else
    echo "3. tor: era già acceso prima dello start, resta com'è"
fi
rmdir "$STATO" 2>/dev/null

[ $ERRORI -eq 0 ] && echo "tor: da adesso si esce di nuovo col proprio indirizzo IP"
exit $ERRORI
