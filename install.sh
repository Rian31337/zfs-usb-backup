#!/bin/bash
# Uruchom jako root w tym katalogu: bash install.sh
# Po kazdej zmianie listy pooli w /etc/usb-backup.conf uruchom ponownie.
set -euo pipefail

if [ ! -f /etc/usb-backup.conf ]; then
  install -m 0600 usb-backup.conf.example /etc/usb-backup.conf
  echo "Utworzono /etc/usb-backup.conf - ustaw w nim swoje poole i datasety, potem uruchom install.sh ponownie."
  exit 0
fi
declare -A POOL_DATASETS=()
KEYFILE="/root/.usbbackup.key"
. /etc/usb-backup.conf
[ "${#POOL_DATASETS[@]}" -gt 0 ] || { echo "Brak pooli w /etc/usb-backup.conf" >&2; exit 1; }
POOLS=$(IFS='|'; echo "${!POOL_DATASETS[*]}")

apt-get install -y sanoid smartmontools curl openssl

mkdir -p /etc/sanoid/usb
# istniejaca konfiguracja sanoid nie jest nadpisywana
[ -f /etc/sanoid/sanoid.conf ] || echo "UWAGA: brak /etc/sanoid/sanoid.conf - przygotuj go wg sanoid.conf.example"
[ -f /etc/sanoid/usb/sanoid.conf ] || echo "UWAGA: brak /etc/sanoid/usb/sanoid.conf - przygotuj go wg sanoid-usb.conf.example"
ln -sf /usr/share/sanoid/sanoid.defaults.conf /etc/sanoid/usb/sanoid.defaults.conf

install -m 0755 usb-backup.sh /usr/local/sbin/usb-backup
cp usb-backup@.service /etc/systemd/system/
sed "/ENV{/s/@POOLS@/$POOLS/" 99-usb-backup.rules.in > /etc/udev/rules.d/99-usb-backup.rules
systemctl daemon-reload
udevadm control --reload

if [ ! -f "$KEYFILE" ]; then
  echo "Generowanie hasla szyfrowania $KEYFILE (ZAPISZ JE W MENEDZERZE HASEL)"
  (umask 077; openssl rand -base64 30 | tr -d '\n' > "$KEYFILE")
fi
echo "Gotowe. Nowy dysk przygotuj wg README."
