#!/bin/bash

# NOTA
# prepara la macchina per la VPN di Riseup, come nella puntata di The Linux Nerd
# su Riseup; non accende niente, quello lo fa va.riseup.start.sh
#
# 1. installa il client ( riseup-vpn ) e gli strumenti per i controlli
# 2. scarica il certificato della CA di Riseup e ne controlla l'impronta
#
# uso:
#
#   va.riseup.setup.sh             installa e scarica il certificato
#   va.riseup.setup.sh ripristina  toglie il certificato e il PPA, se lo aveva
#                                  aggiunto lo script; i pacchetti restano
#
# NOTA
# il client di Debian e Kali ( 0.25.8 ) ha dentro la CA vecchia, scaduta il
# 28/04/2024, e da solo non si collega: va.riseup.start.sh gli mette al posto
# giusto quella nuova, che è questa
#
# NOTA
# l'impronta della CA è fissata qui sotto, letta il 28/12/2026; la CA scade il
# 03/11/2031: se Riseup la cambia prima, lo script si ferma e l'impronta nuova va
# controllata alla fonte prima di scriverla qui
#
# NOTA
# lo snap di riseup-vpn non è più mantenuto, e qui non si usa

CARTELLA="/usr/local/share/va.riseup"
CA="$CARTELLA/ca.crt"
SEGNO="$CARTELLA/ppa"
URL="https://black.riseup.net/ca.crt"
IMPRONTA="82:5F:E0:69:5D:01:34:E7:B7:C8:0D:D6:24:CF:33:78:0D:8E:5E:7F:BD:78:2C:A0:C8:A8:7E:24:E1:08:B4:68"
PPA="ppa:leapcodes/riseup-vpn"
PACCHETTI="riseup-vpn curl openssl gnupg dirmngr iproute2 procps"
export LC_ALL=C.UTF-8

if [ "$(id -u)" -ne 0 ]; then
    echo "servono i permessi di root"
    exit 1
fi

if pgrep -x riseup-vpn >/dev/null; then
    echo "riseup-vpn è acceso, prima lancia va.riseup.stop.sh"
    exit 1
fi

# ripristino
if [ "$1" = "ripristina" ]; then
    if [ -f "$SEGNO" ]; then
        add-apt-repository -y -r "$PPA" || exit 1
        echo "tolto $PPA"
    fi
    rm -f "$CA" "$SEGNO"
    rmdir "$CARTELLA" 2>/dev/null
    echo "tolto il certificato di Riseup, i pacchetti restano installati"
    exit 0
fi

# vero se apt ha una versione di riseup-vpn da installare
disponibile() {
    apt-cache policy riseup-vpn | grep 'Candidate:' | grep -qv '(none)'
}

# 1. pacchetti; il PPA serve solo alle Ubuntu che non hanno il pacchetto
echo "1. installo $PACCHETTI"
mkdir -p -m 755 "$CARTELLA" || exit 1
apt-get update -qq
if ! disponibile; then
    if ! grep -qE '^ID(_LIKE)?=.*ubuntu' /etc/os-release; then
        echo "ERRORE: riseup-vpn non è nei repository di questa distribuzione"
        exit 1
    fi
    echo "   riseup-vpn non è nei repository, aggiungo $PPA"
    apt-get install -y -qq software-properties-common || exit 1
    add-apt-repository -y "$PPA" || exit 1
    touch "$SEGNO"
    apt-get update -qq
fi
apt-get install -y -qq $PACCHETTI || exit 1
if command -v snap >/dev/null 2>&1 && snap list riseup-vpn >/dev/null 2>&1; then
    echo "   ATTENZIONE: c'è anche lo snap, non più mantenuto; si toglie con: snap remove riseup-vpn"
fi

# 2. la CA; si installa solo se l'impronta è quella giusta
TMP=$(mktemp) || exit 1
trap 'rm -f "$TMP"' EXIT
if ! curl -fsS -m 30 -o "$TMP" "$URL"; then
    echo "ERRORE: non riesco a scaricare $URL"
    exit 1
fi
LETTA=$(openssl x509 -in "$TMP" -noout -fingerprint -sha256 2>/dev/null | cut -d= -f2)
if [ "$LETTA" != "$IMPRONTA" ]; then
    echo "ERRORE: IL CERTIFICATO DI RISEUP NON HA L'IMPRONTA ATTESA, non lo installo"
    echo "   attesa: $IMPRONTA"
    echo "   letta:  ${LETTA:-nessuna, non è un certificato}"
    exit 1
fi
if ! openssl x509 -in "$TMP" -noout -checkend 0 >/dev/null; then
    echo "ERRORE: IL CERTIFICATO DI RISEUP È SCADUTO"
    exit 1
fi
# si riscrive con openssl, così nel file c'è solo il certificato controllato
openssl x509 -in "$TMP" -out "$CA" && chmod 644 "$CA" || exit 1
echo "2. certificato in $CA, $(openssl x509 -in "$CA" -noout -enddate | sed 's/notAfter=/scade il /')"

echo "riseup: per accendere la VPN va.riseup.start.sh ( da utente ), per controllare va.riseup.test.sh"
