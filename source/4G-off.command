#!/bin/bash
# 4G-off.command — отключение ТОЛЬКО 4G-модема (не трогает Wi-Fi/VPN)

echo "╔══════════════════════════════════════════╗"
echo "║         ОТКЛЮЧЕНИЕ 4G-МОДЕМА             ║"
echo "╚══════════════════════════════════════════╝"
echo ""

# Находим PID только нашего pppd (который работает с usbmodem)
PPP_PID=$(pgrep -f "pppd /dev/cu.usbmodem" | head -1)

if [ -z "$PPP_PID" ]; then
  echo "⚠  4G-модем уже не подключён (pppd не найден)"
  echo ""
  echo "Wi-Fi и другие подключения работают в штатном режиме."
  echo ""
  echo "Нажми Enter для выхода..."
  read
  exit 0
fi

echo "Отключаю 4G-модем (PID: $PPP_PID)..."
sudo kill $PPP_PID 2>/dev/null

sleep 2

# Проверяем что убился
if pgrep -f "pppd /dev/cu.usbmodem" >/dev/null 2>&1; then
  echo "❌ Не удалось отключить (pppd всё ещё работает)"
  echo "   Попробуй: sudo kill -9 $PPP_PID"
else
  echo "✅ Подключение модема выключено"
  echo ""
  echo "Wi-Fi и другие сетевые подключения остались в работе."
  echo "Можешь отключить модем от USB или оставить для следующего раза."
fi

echo ""
echo "Нажми Enter для выхода..."
read