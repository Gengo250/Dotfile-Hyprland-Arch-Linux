#!/usr/bin/env bash

set -euo pipefail

YEAR=$(date +%Y)
MONTH=$(date +%m)
TODAY=$(date +%-d)

MONTH_NAME=$(LC_ALL=pt_BR.utf8 date +%B)
MONTH_NAME="${MONTH_NAME^}"
CURRENT_DATE=$(LC_ALL=pt_BR.utf8 date '+%a, %-d %b')

FIRST_DAY=$(date -d "$YEAR-$MONTH-01" +%u)
DAYS_IN_MONTH=$(date -d "$YEAR-$MONTH-01 +1 month -1 day" +%d)

echo '(box :orientation "vertical" :class "calendar-grid" :spacing 1 :halign "fill" :valign "center" :vexpand true :hexpand true'

echo '  (box :orientation "horizontal" :class "calendar-header" :space-evenly false :hexpand true'
echo "    (label :class \"calendar-title\" :text \"$MONTH_NAME $YEAR\" :xalign 0 :hexpand true)"
echo "    (label :class \"calendar-today-label\" :text \"Hoje · $CURRENT_DATE\" :xalign 1)"
echo '  )'

echo '  (box :orientation "horizontal" :class "weekdays"'
for day in Seg Ter Qua Qui Sex Sáb Dom; do
    echo "    (label :text \"$day\" :class \"weekday\")"
done
echo '  )'

COUNT=1
ROW="    (box :orientation \"horizontal\" :space-evenly true"

for ((i=1; i<FIRST_DAY; i++)); do
    ROW="$ROW (label :text \" \")"
    COUNT=$((COUNT + 1))
done

for ((d=1; d<=DAYS_IN_MONTH; d++)); do
    TEXT=$(printf "%2d" "$d")
    CLASS="day"
    [[ "$d" -eq "$TODAY" ]] && CLASS="day today"
    ROW="$ROW (label :text \"$TEXT\" :class \"$CLASS\")"

    if (( COUNT % 7 == 0 )); then
        echo "$ROW)"
        ROW="    (box :orientation \"horizontal\" :space-evenly true"
    fi
    COUNT=$((COUNT + 1))
done

REMAINING=$(( (COUNT - 1) % 7 ))
if (( REMAINING != 0 )); then
    for ((i=REMAINING; i<7; i++)); do
        ROW="$ROW (label :text \" \")"
    done
    echo "$ROW)"
fi

echo ')'
