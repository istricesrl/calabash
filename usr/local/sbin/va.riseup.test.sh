#!/bin/bash

# NOTA
# controlla che la VPN di Riseup protegga davvero, e che ci si possa ancora
# fidare di Riseup; i controlli sono quelli della puntata di The Linux Nerd su
# Riseup:
#
# 1. il client è acceso e il tunnel è su
# 2. i cinque controlli di va.vpn.check.sh: tunnel, full tunnel, DNS leak, IPv6,
#    indirizzo pubblico
# 3. il firewall anti leak del client ( kill switch ) è acceso
# 4. il kill switch tiene: un programma che prova a uscire dalla scheda di rete,
#    saltando il tunnel, non ci riesce
# 5. il warrant canary di Riseup è firmato e rinnovato
#    ( va.vpn.riseup.canary.check.sh )
#
# uso:
#
#   va.riseup.test.sh
#
# NOTA
# funziona da utente; se si lancia da root, va.vpn.check.sh commenta anche in
# /etc/resolv.conf i nameserver fuori dal tunnel ( si torna indietro con
# va.vpn.check.sh ripristina )
#
# NOTA
# a VPN spenta il controllo fallisce, ma il canary si guarda lo stesso: conviene
# saperlo prima di accenderla
#
# NOTA
# lo script esce con il numero di controlli falliti, quindi 0 vuol dire tutto ok

QUI="$(dirname "$0")"
HELPER="/usr/sbin/bitmask-root"
CANARY="https://riseup.net/canary"
# un indirizzo e non un nome, così la prova non dipende dal DNS
SONDA="https://1.1.1.1/cdn-cgi/trace"
ERRORI=0

errore() {
    echo "$*"
    ERRORI=$((ERRORI+1))
}

# 1. il client e il tunnel
TUN=$(ip -o link show up | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -E '^tun' | head -1)
if ! pgrep -x riseup-vpn >/dev/null; then
    errore "1. CLIENT SPENTO: riseup-vpn non è acceso, lancia va.riseup.start.sh"
    TUN=""
elif [ -z "$TUN" ]; then
    errore "1. TUNNEL SPENTO: il client è acceso ma non è collegato"
else
    echo "1. client: acceso, tunnel $TUN"
fi

if [ -n "$TUN" ]; then
    # 2. i controlli comuni a tutte le VPN
    echo "2. controlli di va.vpn.check.sh:"
    "$QUI/va.vpn.check.sh" 2>&1 | sed 's/^/   /'
    ERRORI=$((ERRORI+PIPESTATUS[0]))

    # 3. il kill switch; root chiama l'helper da sé, l'utente con pkexec
    PK="pkexec"
    [ "$(id -u)" -eq 0 ] && PK=""
    $PK "$HELPER" firewall isup >/dev/null 2>&1
    case $? in
        0) echo "3. kill switch: il firewall del client è acceso" ;;
        1) errore "3. KILL SWITCH SPENTO: se cade il tunnel si esce in chiaro" ;;
        *) errore "3. KILL SWITCH: non riesco a controllarlo con $HELPER" ;;
    esac

    # 4. la prova: uscire apposta dalla scheda di rete, fuori dal tunnel
    SCHEDA=$(ip -4 route show default | grep -oP 'dev \K\S+' | grep -vE '^(tun|wg|tap)' | head -1)
    if [ -z "$SCHEDA" ]; then
        errore "4. FUORI DAL TUNNEL: non trovo la scheda di rete, prova non fatta"
    else
        IP=$(curl -4 -s -m 10 --interface "$SCHEDA" "$SONDA" 2>/dev/null | grep -oP '^ip=\K.*')
        if [ -z "$IP" ]; then
            echo "4. fuori dal tunnel: da $SCHEDA non si esce"
        else
            errore "4. FUORI DAL TUNNEL: DA $SCHEDA SI ESCE come $IP"
        fi
    fi
else
    echo "2-4. leak e kill switch: a VPN spenta non si possono controllare"
fi

# 5. il canary; se il sito non risponde non è un allarme, ma nemmeno un ok
if ! curl -fsSL -m 30 -o /dev/null "$CANARY" 2>/dev/null; then
    errore "5. CANARY: $CANARY non risponde, controllo non fatto"
else
    echo "5. canary:"
    "$QUI/va.vpn.riseup.canary.check.sh" 2>&1 | sed 's/^/   /'
    case ${PIPESTATUS[0]} in
        0) ;;
        1) errore "   CANARY IN RITARDO: Riseup non l'ha rinnovato, prima di usarla leggi $CANARY" ;;
        *) errore "   CANARY NON VERIFICATO: la firma manca o non torna, prima di usarla leggi $CANARY" ;;
    esac
fi

# esito
if [ $ERRORI -eq 0 ]; then
    echo "riseup: tutti i controlli superati"
else
    echo "riseup: $ERRORI controlli falliti"
fi
exit $ERRORI
