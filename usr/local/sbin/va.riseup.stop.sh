#!/bin/bash

# NOTA
# spegne la VPN accesa con va.riseup.start.sh: chiude il client, poi il tunnel e
# il firewall anti leak del client, se sono rimasti su, e controlla che non resti
# niente
#
# uso:
#
#   va.riseup.stop.sh
#
# NOTA
# va lanciato dallo stesso utente dello start, non da root
#
# NOTA
# da questo momento i programmi escono di nuovo col vero indirizzo IP, anche
# quelli rimasti aperti: prima di lanciarlo conviene chiuderli
#
# NOTA
# lo script esce con il numero di cose che non si sono spente

HELPER="/usr/sbin/bitmask-root"
ERRORI=0

if [ "$(id -u)" -eq 0 ]; then
    echo "va lanciato dallo stesso utente dello start, non da root"
    exit 1
fi

errore() {
    echo "$*"
    ERRORI=$((ERRORI+1))
}

# 1. il client; col client finisce da solo anche il ciclo del certificato
pkill -u "$UID" -x riseup-vpn
FINO=$((SECONDS+10))
while pgrep -u "$UID" -x "[r]iseup-vpn" >/dev/null && [ $SECONDS -lt $FINO ]; do sleep 0.2; done
if pgrep -u "$UID" -x riseup-vpn >/dev/null; then
    errore "1. CLIENT: NON SI CHIUDE, chiudilo dalla sua finestra"
else
    echo "1. client: chiuso"
fi

if [ ! -x "$HELPER" ]; then
    echo "2-3. tunnel e firewall: $HELPER non c'è, niente da spegnere"
    exit $ERRORI
fi

# 2. il tunnel; l'helper ferma solo l'openvpn del client, e se non c'è non fa niente
pkexec "$HELPER" openvpn stop >/dev/null 2>&1
FINO=$((SECONDS+10))
while pgrep -f "[L]EAPOPENVPN" >/dev/null && [ $SECONDS -lt $FINO ]; do sleep 0.5; done
if pgrep -f "[L]EAPOPENVPN" >/dev/null; then
    errore "2. TUNNEL: OPENVPN È ANCORA ACCESO"
else
    echo "2. tunnel: spento"
fi

# 3. il firewall; se restasse su, la macchina rimarrebbe senza rete
if pkexec "$HELPER" firewall isup >/dev/null 2>&1; then
    pkexec "$HELPER" firewall stop >/dev/null 2>&1
fi
pkexec "$HELPER" firewall isup >/dev/null 2>&1
SU=$?
case $SU in
    0) errore "3. FIREWALL: LE REGOLE DEL CLIENT SONO ANCORA SU, toglile con: sudo $HELPER firewall stop" ;;
    1) echo "3. firewall: regole del client tolte" ;;
    *) errore "3. FIREWALL: NON RIESCO A CONTROLLARLO, pkexec esce con $SU" ;;
esac

# esito
if [ $ERRORI -eq 0 ]; then
    echo "riseup: da adesso si esce di nuovo col proprio indirizzo IP"
else
    echo "riseup: $ERRORI cose non si sono spente"
fi
exit $ERRORI
