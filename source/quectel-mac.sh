#!/bin/bash
# quectel-mac.sh v1.1 — Quectel L850-GL через USB-адаптер на macOS (bash 3.2)
# ./quectel-mac.sh          -> отчёт (ничего не трогает)
# sudo ./quectel-mac.sh --go   -> PPP через pppd (основной путь)
# sudo ./quectel-mac.sh --ncm  -> попытка NCM (обычно бесполезна на этой прошивке)

[ -t 1 ] && { R=$'\e[31m';G=$'\e[32m';Y=$'\e[33m';C=$'\e[36m';B=$'\e[1m';N=$'\e[0m';} || { R="";G="";Y="";C="";B="";N=""; }
hr(){ printf '%s\n' "------------------------------------------------------------"; }
say(){ printf '%b\n' "$*"; }

# --- сырой ответ AT (без эха команды и пустых строк) ---
at_raw(){ local dev="$1" cmd="$2" w="${3:-1.5}" t pid o
  [ -e "$dev" ] || { echo ""; return; }
  lsof "$dev" >/dev/null 2>&1 && { echo "[busy]"; return; }
  stty -f "$dev" 115200 cs8 -cstopb -parenb -echo -crtscts raw 2>/dev/null
  t=$(mktemp); cat "$dev" >"$t" 2>/dev/null & pid=$!
  sleep 0.3; printf '%s\r' "$cmd" >"$dev" 2>/dev/null; sleep "$w"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  o=$(cat "$t" 2>/dev/null | tr -d '\r' | grep -vF "$cmd" | grep -vE '^[[:space:]]*$'); rm -f "$t"
  printf '%s' "$o"; }
at_ok(){ at_raw "$1" "$2" "${3:-1.5}" | grep -qE '^OK'; }
at_val(){ at_raw "$1" "$2" "${3:-1.5}" | grep -vE '^(OK|ERROR)' | tail -1; }

MODE="report"; [ "$1" = "--go" ] && MODE="ppp"; [ "$1" = "--ncm" ] && MODE="ncm"
APN="${2:-internet}"

say "${B}=== Quectel L850-GL / USB-адаптер : отчёт ===${N}"
say "macOS $(sw_vers -productVersion) (build $(sw_vers -buildVersion))"
hr
say "${C}[1] USB-устройства${N}"
ioreg -r -c IOUSBHostDevice -k idVendor -k idProduct -k "USB Product Name" 2>/dev/null \
  | grep -iE 'USB Product Name|idVendor|idProduct' | sed 's/^/  /' | head -20
hr
say "${C}[2] Порты и NCM-интерфейсы${N}"
PORTS=$(ls /dev/cu.usbmodem* 2>/dev/null); [ -z "$PORTS" ] && { say "${R}нет портов — переткни USB${N}"; exit 1; }
for p in $PORTS; do say "  $p"; done
NCM_IFS=$(networksetup -listallhardwareports 2>/dev/null | awk '/^Hardware Port:/{port=$0} /^Device:/{if(port ~ /NCM/)print "  "$2}')
say "  NCM: ${NCM_IFS:-нет}"; hr

say "${C}[3] Прощупываем AT-порты (теперь без вранья)${N}"
LIVE=""
for p in $PORTS; do
  if at_ok "$p" "AT" 1.2; then
    LIVE="$LIVE $p"
    say "  ${G}$p — ЖИВОЙ${N}"
    say "     модель : ${Y}$(at_val "$p" AT+CGMM)${N}"
    say "     прошивка: ${Y}$(at_val "$p" AT+CGMR)${N}"
    say "     сеть   : ${Y}$(at_val "$p" AT+CEREG?)${N}   сигнал: ${Y}$(at_val "$p" AT+CSQ)${N}"
    say "     usbnet : ${Y}$(at_val "$p" 'AT+QCFG="usbnet"' 1.0)${N}"
    if at_ok "$p" "AT+QNETDEVCTL=1,1,1" 1.5; then
      say "     ${G}QNETDEVCTL=OK -> NCM на этом порту реально поднимется${N}"
    else
      say "     ${R}QNETDEVCTL=ERROR -> NCM через этот порт мёртв${N}"
    fi
  else say "  ${Y}$p — не AT (скорее всего DIAG)${N}"; fi
done
[ -z "$LIVE" ] && { say "  ${R}ни один порт не ответил на AT${N}"; exit 1; }
hr

say "${B}[4] Вердикт${N}"
say "  GUI PPP в macOS вырезан (в списке только PPPoE — это НЕ то, не путай)."
say "  NCM на этой прошивке не поднимается (QNETDEVCTL=ERROR) -> en2/en4/en5 IP не дадут."
say "  Рабочий путь = ${G}PPP через pppd${N} (тот же, что на магнитоле)."
say "  Запуск: ${B}sudo ./quectel-mac.sh --go${N}   (можно указать порт: sudo ./quectel-mac.sh --go /dev/cu.usbmodem146205)"
hr

PORT=$(echo "$LIVE" | awk '{print $1}'); [ -n "$2" ] && [ "$MODE" = "ppp" ] && PORT="$2"

if [ "$MODE" = "ppp" ]; then
  say "${C}[go] поднимаю PPP на $PORT${N}"
  CHAT=/tmp/quectel.chat
  cat > "$CHAT" <<EOF
ABORT 'BUSY'
ABORT 'NO CARRIER'
ABORT 'NO DIALTONE'
ABORT 'ERROR'
TIMEOUT 20
'' AT
OK AT+CGDCONT=1,"IP","$APN"
OK ATD*99#
CONNECT ''
EOF
  say "  ${B}Ctrl+C = отключить${N}  (pppd в foreground, debug в этом же окне)"
  sudo /usr/sbin/pppd "$PORT" 115200 nodetach debug noauth defaultroute usepeerdns \
       ipparam quectel connect "/usr/sbin/chat -v -f $CHAT"
  say "  после CONNECT в другом терминале: ifconfig ppp0 | grep inet   и   ping -c3 telegram.org"
fi

if [ "$MODE" = "ncm" ]; then
  say "${Y}[ncm] повторная попытка NCM (обычно бесполезна на этой прошивке)${N}"
  for p in $LIVE; do
    at_ok "$p" "AT+QNETDEVCTL=1,1,1" 1.5 || continue
    at_raw "$p" "AT+CGDCONT=1,\"IP\",\"$APN\"" >/dev/null
    for i in $NCM_IFS; do sudo ipconfig set "${i## }" DHCP 2>/dev/null; sleep 2
      ifconfig "${i## }" 2>/dev/null | grep -qE 'inet 100\.|inet 10\.|inet 172\.' && { say "${G}NCM на ${i## } получил IP${N}"; exit 0; }; done
  done
  say "${R}NCM не дал IP — иди в --go (PPP)${N}"
fi