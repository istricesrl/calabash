#!/bin/bash

# NOTA
# controlla il warrant canary di Riseup ( https://riseup.net/canary ): scarica la
# pagina, estrae il blocco firmato, verifica la firma con la chiave di Riseup e
# controlla che sia stato rinnovato all'ultima scadenza ( 1 febbraio, maggio,
# agosto, novembre )
#
# uso:
#
#   va.vpn.riseup.canary.check.sh [TOLLERANZA]
#
# TOLLERANZA sono i giorni di ritardo accettati dopo la scadenza ( default 14:
# di solito rifirmano con qualche giorno di ritardo )
#
# NOTA
# l'impronta della chiave è fissata qui sotto, non presa dalla pagina; la chiave
# si scarica da keys.openpgp.org solo la prima volta, in un portachiavi a parte
# ( ~/.cache/va.vpn.riseup.canary ) che non tocca quello dell'utente
#
# NOTA
# esce con 0 se il canary è a posto, 1 se è in ritardo oltre la tolleranza,
# 2 se la firma manca o non è valida

URL="https://riseup.net/canary"
IMPRONTA="4E0791268F7C67EABE88F1B03043E2B7139A768E"
KEYSERVER="hkps://keys.openpgp.org"
TOLLERANZA="${1:-14}"
export GNUPGHOME="$HOME/.cache/va.vpn.riseup.canary"
export LC_ALL=C

# portachiavi dedicato
mkdir -p -m 700 "$GNUPGHOME"
if ! gpg --batch --list-keys "$IMPRONTA" >/dev/null 2>&1; then
    gpg --batch --keyserver "$KEYSERVER" --recv-keys "$IMPRONTA" >/dev/null 2>&1
fi

# il blocco firmato dalla pagina
BLOCCO=$(curl -s --max-time 30 "$URL" | sed -n '/BEGIN PGP SIGNED MESSAGE/,/END PGP SIGNATURE/p' \
    | sed -e 's/<[^>]*>//g' -e 's/&quot;/"/g' -e "s/&#39;/'/g" -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g')
if [ -z "$BLOCCO" ]; then
    echo "canary riseup: ALLARME, nella pagina non c'è più il blocco firmato"
    exit 2
fi

# verifica della firma, con la chiave giusta
STATO=$(echo "$BLOCCO" | gpg --batch --status-fd 1 --verify 2>/dev/null)
CHIAVE=$(echo "$STATO" | awk '/VALIDSIG/ {print $3}')
QUANDO=$(echo "$STATO" | awk '/VALIDSIG/ {print $5}')
if [ "$CHIAVE" != "$IMPRONTA" ]; then
    echo "canary riseup: ALLARME, firma non valida o di un'altra chiave"
    exit 2
fi
FIRMATO=$(date -d "@$QUANDO" '+%Y-%m-%d')
echo "canary riseup: firma valida, apposta il $(date -d "$FIRMATO" '+%d/%m/%Y')"

# la notizia del giorno, che prova che non è stato firmato prima
NOTIZIA=$(echo "$BLOCCO" | grep -oP '^1\. \Khttps?://\S+')
[ -n "$NOTIZIA" ] && echo "notizia citata: $NOTIZIA"

# l'ultima scadenza passata: il primo di febbraio, maggio, agosto o novembre
ANNO=$(date '+%Y')
MESE=$(date '+%-m')
SCAD=""
for M in 11 8 5 2; do
    if [ "$MESE" -ge "$M" ]; then
        SCAD=$(printf '%s-%02d-01' "$ANNO" "$M")
        break
    fi
done
[ -z "$SCAD" ] && SCAD="$((ANNO-1))-11-01"

# rinnovato in tempo ( una settimana prima della scadenza vale )
S_FIRMATO=$(date -d "$FIRMATO" '+%s')
S_SCAD=$(date -d "$SCAD" '+%s')
if [ "$S_FIRMATO" -ge $((S_SCAD - 7*86400)) ]; then
    echo "OK: rinnovato per la scadenza del $(date -d "$SCAD" '+%d/%m/%Y')"
    exit 0
fi
RITARDO=$(( ( $(date '+%s') - S_SCAD ) / 86400 ))
if [ "$RITARDO" -le "$TOLLERANZA" ]; then
    echo "OK: la scadenza del $(date -d "$SCAD" '+%d/%m/%Y') è passata da $RITARDO giorni, nella tolleranza di $TOLLERANZA"
    exit 0
fi
echo "canary riseup: ALLARME, doveva essere rifirmato il $(date -d "$SCAD" '+%d/%m/%Y'), $RITARDO giorni fa"
exit 1
