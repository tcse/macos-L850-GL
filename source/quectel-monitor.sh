#!/bin/bash
# quectel-monitor.sh — dashboard 4G-модема (исправлен выбор AT-порта, добавлены оператор/APN/трафик)
DIR="$(cd "$(dirname "$0")" && pwd)"
[ -t 1 ] && { R=$'\e[31m';G=$'\e[32m';Y=$'\e[33m';C=$'\e[36m';B=$'\e[1m';N=$'\e[0m';} || { R="";G="";Y="";C="";B="";N=""; }
LOG="${DIR}/quectel-monitor.log"
exec 2>>"$LOG"

# --- найти СВОБОДНЫЙ AT-порт: пропустить тот, что держит pppd ---
AT_PORT=""
for p in /dev/cu.usbmodem*; do
  [ -e "$p" ] || continue
  # порт занят pppd (или screen/minicom) — пропускаем
  pgrep -f "pppd $p" >/dev/null 2>&1 && continue
  lsof "$p" 2>/dev/null | grep -qE 'screen|minicom|picocom' && continue
  [ -w "$p" ] || continue
  # проверяем, что это реально AT-порт, а не DIAG
  stty -f "$p" 115200 cs8 -cstopb -parenb -echo -crtscts raw 2>/dev/null
  t=$(mktemp); cat "$p" >"$t" 2>/dev/null & pid=$!
  sleep 0.3; printf 'AT\r' >"$p" 2>/dev/null; sleep 1.0
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  if grep -q OK "$t" 2>/dev/null; then AT_PORT="$p"; fi
  rm -f "$t"
  [ -n "$AT_PORT" ] && break
done

at_cmd(){ local c="$1" w="${2:-1.0}" t pid o
  [ -n "$AT_PORT" ] || { echo ""; return; }
  stty -f "$AT_PORT" 115200 cs8 -cstopb -parenb -echo -crtscts raw 2>/dev/null
  t=$(mktemp); cat "$AT_PORT" >"$t" 2>/dev/null & pid=$!
  sleep 0.3; printf '%s\r' "$c" >"$AT_PORT" 2>/dev/null; sleep "$w"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  o=$(tr -d '\r' <"$t" | grep -vF "$c" | grep -vE '^(OK|ERROR)?$' | tail -1)
  rm -f "$t"; printf '%s' "$o"; }

# оператор: +COPS: 0,0,"life:)",7 -> имя + режим
parse_cops(){ local r="$1" name act
  name=$(printf '%s' "$r" | sed -n 's/.*"\([^"]*\)".*/\1/p')
  act=$(printf '%s' "$r" | awk -F',' '{print $NF}' | tr -d ' ')
  case "$act" in
    7) mode="LTE";; 2) mode="GSM";; 0) mode="UMTS";; 8) mode="LTE";; *) mode="";;
  esac
  [ -z "$name" ] && name="?"
  printf '%s %s' "$name" "$mode"; }

# APN: +CGDCONT: 1,"IP","internet","0.0.0.0",... -> 3-е поле
parse_apn(){ printf '%s' "$1" | sed -n 's/.*"IP","\([^"]*\)".*/\1/p'; }

csq_to_bar(){
  local csq=$1
  [ -z "$csq" ] && { echo "${Y}— (порт занят)${N}"; return; }
  [ "$csq" = "99" ] && { echo "${R}нет сигнала${N}"; return; }
  local dbm=$(( -113 + 2*csq ))
  local filled=$(( csq * 10 / 31 )); [ $filled -gt 10 ] && filled=10
  local empty=$(( 10 - filled ))
  local bar=""
  for i in $(seq 1 $filled); do bar="${bar}█"; done
  for i in $(seq 1 $empty); do bar="${bar}░"; done
  local color=$G
  [ $csq -lt 10 ] && color=$Y
  [ $csq -lt 5 ] && color=$R
  echo "${color}[${bar}] ${csq}/31 (${dbm} dBm)${N}"; }

fmt_bytes(){ awk -v b="$1" 'BEGIN{
  if(b>=1073741824) printf "%.2f ГБ", b/1073741824;
  else if(b>=1048576) printf "%.1f МБ", b/1048576;
  else if(b>=1024) printf "%.0f КБ", b/1024;
  else printf "%d Б", b; }'; }

get_bytes(){ netstat -ib | awk '$1=="ppp0" && $3 ~ /^<Link/ {print $6, $9; exit}'; }

prev_rx=0; prev_tx=0; start_time=$(date +%s)

while true; do
  clear
  echo "${B}╔══════════════════════════════════════════╗${N}"
  echo "${B}║       4G МОДЕМ — МОНИТОРИНГ              ║${N}"
  echo "${B}╚══════════════════════════════════════════╝${N}"
  echo ""

  if ! ifconfig ppp0 >/dev/null 2>&1; then
    echo "${R}  ⚠  ppp0 не активен — модем не подключён${N}"
    echo "  Запусти: ./4G.command"
    echo ""
    echo "  Ctrl+C для выхода"
    sleep 3
    continue
  fi

  IP=$(ifconfig ppp0 | awk '/inet /{print $2}')
  echo "  ${C}IP-адрес:${N}   ${B}${IP}${N}"

  # оператор + режим
  if [ -n "$AT_PORT" ]; then
    OPS=$(parse_cops "$(at_cmd 'AT+COPS?' 1.2)")
    echo "  ${C}Оператор:${N} ${G}${OPS:-?}${N}"
    APN=$(parse_apn "$(at_cmd 'AT+CGDCONT?' 1.2)")
    echo "  ${C}APN:${N}      ${APN:-?}"
    CSQ=$(at_cmd 'AT+CSQ' 1.2 | grep -oE '[0-9]+' | head -1)
    echo "  ${C}Сигнал:${N}   $(csq_to_bar "$CSQ")"
  else
    echo "  ${C}Оператор:${N} ${Y}AT-порт недоступен${N}"
    echo "  ${C}APN:${N}      —"
    echo "  ${C}Сигнал:${N}   ${Y}—${N}"
  fi
  echo ""

  read cur_rx cur_tx < <(get_bytes)
  [ -z "$cur_rx" ] && cur_rx=0
  [ -z "$cur_tx" ] && cur_tx=0
  if [ "$prev_rx" -gt 0 ]; then
    rx_kbps=$(( (cur_rx - prev_rx) * 8 / 1024 / 2 ))
    tx_kbps=$(( (cur_tx - prev_tx) * 8 / 1024 / 2 ))
    echo "  ${C}Скорость:${N} ↓ ${G}${rx_kbps} кбит/с${N}   ↑ ${Y}${tx_kbps} кбит/с${N}"
  else
    echo "  ${C}Скорость:${N} ↓ -- кбит/с   ↑ -- кбит/с  (измерение...)"
  fi
  echo "  ${C}Трафик:${N}   ↓ ${G}$(fmt_bytes "$cur_rx")${N}   ↑ ${Y}$(fmt_bytes "$cur_tx")${N}  ${C}(за сессию)${N}"
  prev_rx=$cur_rx; prev_tx=$cur_tx
  echo ""

  now=$(date +%s); up=$(( now - start_time ))
  echo "  ${C}Время работы:${N} $(( up / 60 ))м $(( up % 60 ))с"
  echo ""
  echo "${B}╚══════════════════════════════════════════╝${N}"
  echo "  Ctrl+C для выхода"
  sleep 2
done