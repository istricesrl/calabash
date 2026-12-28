#!/bin/bash

# NOTA
# accende la VPN di Riseup, con gli accorgimenti della puntata di The Linux Nerd
# su Riseup:
#
# 1. lancia il client riseup-vpn
# 2. finché il client è acceso, gli tiene al posto giusto il certificato nuovo
#    della CA ( quello che ha dentro è scaduto, vedi va.riseup.setup.sh )
# 3. aspetta che il tunnel sia su e che internet ci passi dentro
#
# uso:
#
#   va.riseup.start.sh         accende
#   va.riseup.start.sh forza   accende anche se ci sono sessioni ssh aperte
#
# NOTA
# va lanciato dal proprio utente, nella sessione grafica, non da root: il client
# ha una finestra, e i permessi per il tunnel se li prende da solo con pkexec
#
# NOTA
# il pulsante di accensione nella finestra si preme a mano: nella 0.25.8
# l'opzione --start-vpn non funziona

CA="/usr/local/share/va.riseup/ca.crt"
LOG="$HOME/.cache/va.riseup.log"
LOGCLIENT="$HOME/.config/leap/systray.log"
SONDA="1.1.1.1"
ATTESA="120"

if [ "$(id -u)" -eq 0 ]; then
    echo "va lanciato dal tuo utente, non da root"
    exit 1
fi

if ! command -v riseup-vpn >/dev/null || [ ! -s "$CA" ]; then
    echo "manca riseup-vpn o il certificato $CA: prima lancia va.riseup.setup.sh"
    exit 1
fi

if [ -z "$DISPLAY$WAYLAND_DISPLAY" ]; then
    echo "serve una sessione grafica, il client ha una finestra"
    exit 1
fi

if pgrep -x riseup-vpn >/dev/null; then
    echo "riseup: il client è già acceso ( per rifarlo, prima va.riseup.stop.sh )"
    exit 0
fi

if [ -d /run/va.tor ]; then
    echo "è acceso il firewall di va.tor, che bloccherebbe la VPN: prima lancia va.tor.stop.sh"
    exit 1
fi

# il primo tunnel attivo, se c'è
tunnel() {
    ip -o link show up | awk -F': ' '{print $2}' | cut -d@ -f1 | grep -E '^(tun|wg|tap)' | head -1
}
if [ -n "$(tunnel)" ]; then
    echo "c'è già un tunnel attivo ( $(tunnel) ), prima spegni quella VPN"
    exit 1
fi

# col cambio di rotta una sessione ssh da fuori si interromperebbe
if [ -n "$(ss -tnH state established '( sport = :22 )')$SSH_CONNECTION" ] && [ "$1" != "forza" ]; then
    echo "ci sono sessioni ssh aperte verso questa macchina, che si potrebbero interrompere"
    echo "se hai un altro modo di entrare: $0 forza"
    exit 1
fi

# 1. il client, staccato dal terminale
mkdir -p "$(dirname "$LOG")"
setsid riseup-vpn > "$LOG" 2>&1 < /dev/null &
sleep 1

# 2. il certificato: il client lo scrive in una cartella nuova a ogni avvio,
# quindi si ricopia di continuo; il ciclo finisce da solo quando finisce il client
setsid bash -c '
    while pgrep -u "$UID" -x "[r]iseup-vpn" >/dev/null; do
        for F in /tmp/leap-*/cacert.pem; do
            [ -O "$F" ] && ! cmp -s "$1" "$F" && cp "$1" "$F"
        done
        sleep 0.2
    done' va.riseup.ciclo "$CA" > /dev/null 2>&1 < /dev/null &

sleep 1
if ! pgrep -x riseup-vpn >/dev/null; then
    echo "ERRORE: IL CLIENT NON PARTE, guarda $LOG"
    exit 1
fi
echo "1. client: acceso"
echo "2. certificato: quello nuovo, da $CA"

# 3. il tunnel
echo "3. tunnel: PREMI IL PULSANTE DI ACCENSIONE nella finestra di RiseupVPN ( aspetto $ATTESA secondi )"
SU=""
FINO=$((SECONDS+ATTESA))
while [ -z "$SU" ] && [ $SECONDS -lt $FINO ] && pgrep -x "[r]iseup-vpn" >/dev/null; do
    sleep 1
    SU=$(ip -4 route get "$SONDA" 2>/dev/null | grep -oE 'dev tun[0-9]+' | cut -d' ' -f2)
done
if [ -z "$SU" ]; then
    echo "ERRORE: IL TUNNEL NON È SU, si esce ancora col proprio indirizzo IP"
    echo "   guarda $LOGCLIENT e $LOG"
    echo "   il client, se è rimasto acceso, si chiude con va.riseup.stop.sh"
    exit 1
fi
echo "   $SU $(ip -br -4 addr show dev "$SU" | awk '{print $3}'), internet passa da qui"

echo "riseup: la VPN è accesa, controlla con va.riseup.test.sh"
