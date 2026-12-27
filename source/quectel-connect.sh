#!/bin/bash
# quectel-connect.sh — автоматическое подключение с MTU fix
DIR="$(cd "$(dirname "$0")" && pwd)"
APN="${1:-internet}"

at_raw(){ local d="$1" c="$2" w="${3:-1.5}" t pid o
  [ -e "$d" ] || { echo ""; return; }
  stty -f "$d" 115200 cs8 -cstopb -parenb -echo -crtscts raw 2>/dev/null
  t=$(mktemp); cat "$d" >"$t" 2>/dev/null & pid=$!
  sleep 0.3; printf '%s\r' "$c" >"$d" 2>/dev/null; sleep "$w"
  kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  o=$(cat "$t" 2>/dev/null | tr -d '\r' | grep -vF "$c" | grep -vE '^[[:space:]]*$'); rm -f "$t"
  printf '%s' "$o"; }
at_ok(){ at_raw "$1" "$2" "${3:-1.5}" | grep -qE '^OK'; }

# 1. Найти живой AT-порт
PORT=""
for p in /dev/cu.usbmodem*; do
  [ -e "$p" ] || continue
  if at_ok "$p" AT 1.2; then PORT="$p"; break; fi
done
[ -z "$PORT" ] && { echo "ОШИБКА: нет живого AT-порта"; exit 1; }

# 2. Если уже подключён
if pgrep -f "pppd $PORT" >/dev/null 2>&1; then
  echo "УЖЕ ПОДКЛЮЧЁН (pppd работает)"
  exit 0
fi

# 3. Chat-скрипт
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

# 4. Запуск pppd в фоне
/usr/sbin/pppd "$PORT" 115200 nodetach debug noauth defaultroute usepeerdns \
  ipparam quectel connect "/usr/sbin/chat -v -f $CHAT" \
  >/tmp/pppd.log 2>&1 &

# 5. Ждём IP
for i in 1 2 3 4 5 6 7 8 9 10; do
  sleep 1
  if ifconfig ppp0 2>/dev/null | grep -q 'inet '; then
    IP=$(ifconfig ppp0 | awk '/inet /{print $2}')
    echo "ПОДКЛЮЧЕНО: $IP"
    
    # 6. Исправляем MTU для Telegram (критично!)
    sudo ifconfig ppp0 mtu 1400
    echo "MTU установлен: 1400 (для Telegram)"
    exit 0
  fi
done

echo "ОШИБКА: ppp0 не поднялся. Последние строки лога:"
tail -5 /tmp/pppd.log
exit 1