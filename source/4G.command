#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"

echo "╔══════════════════════════════════════════╗"
echo "║         ПОДКЛЮЧЕНИЕ 4G-МОДЕМА            ║"
echo "╚══════════════════════════════════════════╝"
echo ""

sudo "$DIR/quectel-connect.sh"
RESULT=$?

echo ""
if [ $RESULT -eq 0 ]; then
  echo "✅ Модем подключён! Запускаю мониторинг..."
  echo "   (Ctrl+C — выход из мониторинга, модем продолжит работать)"
  echo ""
  sleep 2
  "$DIR/quectel-monitor.sh"
else
  echo "❌ Ошибка подключения."
  echo "   Проверь: USB, SIM-карту, антенны."
  echo ""
  echo "Нажми Enter для выхода..."
  read
fi