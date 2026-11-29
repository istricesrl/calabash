#!/bin/bash

# NOTA
# controlla che una VPN in full tunnel stia facendo davvero il suo lavoro; i
# controlli sono cinque, gli stessi della puntata di The Linux Nerd su Riseup:
#
# 1. esiste un'interfaccia di tunnel ( tun*, wg*, tap* )
# 2. full tunnel: la rotta verso internet passa dal tunnel ( ip route get )
# 3. DNS leak: ogni nameserver di /etc/resolv.conf si raggiunge dal tunnel
# 4. IPv6: niente traffico IPv6 che esce fuori dal tunnel
# 5. IP pubblico: con che indirizzo, paese e provider ci vede il mondo
#
# uso:
#
#   va.vpn.check.sh             esegue i controlli; da root commenta in
#                               /etc/resolv.conf i nameserver fuori dal tunnel
#   va.vpn.check.sh ripristina  toglie i commenti messi dallo script
#
# NOTA
# i nameserver fuori dal tunnel vengono commentati solo temporaneamente: la riga
# diventa "#va.vpn.check# nameserver ...", e alla riconnessione della VPN ( o
# della rete ) resolv.conf viene comunque riscritto; prima della modifica viene
# salvata una copia in /var/backups/resolv.conf.va.vpn.check
#
# NOTA
# lo script esce con il numero di controlli falliti, quindi 0 vuol dire tutto ok;
# se non c'è nessun tunnel attivo si limita a dirlo ed esce con 0, perché viene
# eseguito anche da va.sys.check.all.sh

RESOLV="/etc/resolv.conf"
SEGNO="#va.vpn.check# "
COPIA="/var/backups/resolv.conf.va.vpn.check"
SONDA4="1.1.1.1"
SONDA6="2606:4700:4700::1111"
ERRORI=0

# ripristino dei nameserver commentati
if [ "$1" = "ripristina" ]; then
    if [ "$(id -u)" -ne 0 ]; then
        echo "per ripristinare $RESOLV servono i permessi di root"
        exit 1
    fi
    sed -i --follow-symlinks "s/^${SEGNO}//" "$RESOLV"
    echo "nameserver ripristinati in $RESOLV:"
    grep '^nameserver' "$RESOLV"
    exit 0
fi

# 1. l'interfaccia del tunnel
TUN=$(ip -o link show up | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -E '^(tun|wg|tap)' | head -1)
if [ -z "$TUN" ]; then
    echo "vpn: nessun tunnel attivo"
    exit 0
fi
echo "1. tunnel: $TUN $(ip -br -4 addr show dev "$TUN" | awk '{print $3}')"

# 2. full tunnel: da dove passa la rotta verso internet
DEV4=$(ip -4 route get "$SONDA4" 2>/dev/null | grep -oP 'dev \K\S+')
if [ "$DEV4" = "$TUN" ]; then
    echo "2. full tunnel: internet passa da $TUN"
else
    echo "2. SPLIT TUNNEL: internet passa da ${DEV4:-nessuna rotta}, non da $TUN"
    ERRORI=$((ERRORI+1))
fi
ip -4 route show | grep -E "^(default|0\.0\.0\.0/1|128\.0\.0\.0/1)" | sed 's/^/   /'

# 3. DNS leak: ogni nameserver deve stare dietro al tunnel
FUORI=""
for NS in $(awk '/^nameserver/ {print $2}' "$RESOLV"); do
    case "$NS" in
        127.*|::1)
            # resolver locale ( systemd-resolved, dnsmasq ): conta dove inoltra lui
            if command -v resolvectl >/dev/null 2>&1; then
                echo "3. dns $NS è un resolver locale, che inoltra a:"
                resolvectl dns 2>/dev/null | grep -v ': *$' | sed 's/^/   /'
            else
                echo "3. dns $NS è un resolver locale: controlla a chi inoltra"
            fi
            continue
            ;;
    esac
    DEVNS=$(ip route get "$NS" 2>/dev/null | grep -oP 'dev \K\S+')
    if [ "$DEVNS" = "$TUN" ]; then
        echo "3. dns $NS: dentro il tunnel"
    else
        echo "3. DNS LEAK: $NS passa da ${DEVNS:-nessuna rotta}"
        FUORI="$FUORI $NS"
        ERRORI=$((ERRORI+1))
    fi
done

# i nameserver fuori dal tunnel si commentano, se si è root
if [ -n "$FUORI" ]; then
    if [ "$(id -u)" -eq 0 ]; then
        cp --dereference "$RESOLV" "$COPIA"
        for NS in $FUORI; do
            sed -i --follow-symlinks "s/^nameserver[[:space:]]\+${NS//./\\.}[[:space:]]*$/${SEGNO}&/" "$RESOLV"
        done
        echo "   commentati in $RESOLV:$FUORI ( copia in $COPIA, si torna indietro con: $0 ripristina )"
        grep -q '^nameserver' "$RESOLV" || echo "   ATTENZIONE: in $RESOLV non resta nessun nameserver attivo"
    else
        echo "   rilancia da root per commentare temporaneamente:$FUORI"
    fi
fi

# 4. IPv6: o non esce, o esce dal tunnel
DEV6=$(ip -6 route get "$SONDA6" 2>/dev/null | grep -oP 'dev \K\S+')
IP6=$(curl -6 -s --max-time 8 https://ifconfig.co 2>/dev/null)
if [ -z "$IP6" ]; then
    echo "4. ipv6: nessuna uscita IPv6, niente leak"
elif [ "$DEV6" = "$TUN" ]; then
    echo "4. ipv6: esce da $TUN come $IP6"
else
    echo "4. IPV6 LEAK: si esce da ${DEV6:-?} come $IP6, fuori dal tunnel"
    ERRORI=$((ERRORI+1))
fi

# 5. come ci vede il mondo
JSON=$(curl -4 -s --max-time 10 https://ifconfig.co/json 2>/dev/null)
if [ -n "$JSON" ]; then
    campo() { echo "$JSON" | grep -oP "\"$1\": *\"\K[^\"]*"; }
    echo "5. ip pubblico: $(campo ip), $(campo country), $(campo asn_org)"
else
    echo "5. IP PUBBLICO: ifconfig.co non risponde"
    ERRORI=$((ERRORI+1))
fi

# esito
if [ $ERRORI -eq 0 ]; then
    echo "vpn: tutti i controlli superati"
else
    echo "vpn: $ERRORI controlli falliti"
fi
exit $ERRORI
