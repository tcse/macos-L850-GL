#!/bin/bash
# 4G-off.command — отключение 4G-модема

echo "Отключаю 4G-модем..."
sudo killall pppd 2>/dev/null

if pgrep -f "pppd /dev/cu.usbmodem" >/dev/null 2>&1; then
  echo "❌ Не удалось отключить (pppd всё ещё работает)"
else
  echo "✅ Модем отключён"
fi

echo ""
echo "Нажми Enter для выхода..."
read