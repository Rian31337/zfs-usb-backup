#!/bin/bash
# Kopia na odlaczane dyski USB - kazdy dysk ma wlasny pool ZFS, a /etc/usb-backup.conf okresla, co sie na niego kopiuje.
# Odpalane automatycznie przez udev + usb-backup@<pool>.service po podlaczeniu dysku,
# recznie: systemctl start usb-backup@<pool>  (log: journalctl -u usb-backup@<pool>)

set -euo pipefail

POOL="${1:?uzycie: usb-backup <pool>}"
CONF="/etc/usb-backup.conf"
declare -A POOL_DATASETS=()
HA_WEBHOOK_URL=""
KEYFILE="/root/.usbbackup.key"
SCRUB_EVERY_DAYS=60
[ -f "$CONF" ] && . "$CONF"
DATASETS="${POOL_DATASETS[$POOL]:-}"
[ -n "$DATASETS" ] || { echo "[usb-backup] pool $POOL nie jest skonfigurowany w $CONF" >&2; exit 1; }
WHAT="$DATASETS"
STATE_DIR="/var/lib/usb-backup/$POOL"
TITLE="Kopia USB ($POOL)"

mkdir -p "$STATE_DIR"

log() { echo "[usb-backup:$POOL] $*"; }

notify() {
  log "$1: $2"
  [ -n "$HA_WEBHOOK_URL" ] || return 0
  curl -fsS -m 10 -X POST -H 'Content-Type: application/json' \
    -d "$(printf '{"title":"%s","message":"%s"}' "$1" "$2")" "$HA_WEBHOOK_URL" >/dev/null || true
}

pool_disk() {
  zpool list -vHP "$POOL" 2>/dev/null | awk '$1 ~ /^\/dev\// {print $1; exit}' | xargs -r readlink -f | sed 's/[0-9]*$//'
}

cleanup_export() {
  zpool list "$POOL" >/dev/null 2>&1 || return 0
  local disk; disk="$(pool_disk)"
  zpool export "$POOL"
  # uspienie i odlaczenie dysku od systemu - bezpieczne wyjecie
  if [ -n "$disk" ] && [ -e "/sys/block/$(basename "$disk")/device/delete" ]; then
    sync
    echo 1 > "/sys/block/$(basename "$disk")/device/delete" || true
  fi
}

on_error() {
  notify "$TITLE: BLAD" "Kopia ${WHAT} nie powiodla sie (linia $1). Sprawdz: journalctl -u usb-backup@$POOL"
  cleanup_export || true
}
trap 'on_error $LINENO' ERR

exec 9>"/run/usb-backup-$POOL.lock"
flock -n 9 || { log "juz trwa"; exit 0; }
# touch /run/usb-backup.pause -> podlaczenie dysku nie odpala kopii (np. do podgladu danych)
[ -e /run/usb-backup.pause ] && { log "wstrzymane (/run/usb-backup.pause)"; exit 0; }

last_scrub=$(cat "$STATE_DIR/last_scrub" 2>/dev/null || echo 0)
scrub_due=0
[ $(( $(date +%s) - last_scrub )) -gt $(( SCRUB_EVERY_DAYS * 86400 )) ] && scrub_due=1
if [ "$scrub_due" = 1 ]; then
  notify "$TITLE: start" "Kopia ${WHAT} ruszyla, dzis tez weryfikacja danych (ok. 30-40 min). Nie odlaczaj dysku."
else
  notify "$TITLE: start" "Kopia ${WHAT} ruszyla (zwykle kilka minut). Nie odlaczaj dysku."
fi

if ! zpool list "$POOL" >/dev/null 2>&1; then
  log "import poola $POOL"
  zpool import -N "$POOL"
fi
if [ "$(zfs get -H -o value keystatus "$POOL")" != "available" ]; then
  zfs load-key -L "file://$KEYFILE" "$POOL"
fi

disk="$(pool_disk)"
pending="$(smartctl -A "$disk" 2>/dev/null | awk '$2=="Current_Pending_Sector"{print $10}')"
start=$(date +%s)

for src in $DATASETS; do
  log "syncoid $src -> ${POOL}/${src#*/}"
  syncoid --quiet "$src" "${POOL}/${src#*/}"
done

log "przycinanie starych snapshotow na dysku USB"
sanoid --configdir=/etc/sanoid/usb --prune-snapshots

scrub_msg=""
if [ "$scrub_due" = 1 ]; then
  log "scrub (weryfikacja sum kontrolnych)"
  zpool scrub -w "$POOL"
  date +%s > "$STATE_DIR/last_scrub"
  errors=$(zpool status "$POOL" | awk '/errors:/{sub(/.*errors: /,""); print}')
  scrub_msg=", scrub: ${errors}"
fi

health=$(zpool list -H -o health "$POOL")
used=$(for src in $DATASETS; do printf "%s %s, " "${src#*/}" "$(zfs list -H -o used "${POOL}/${src#*/}")"; done)
free=$(zfs list -H -o avail "$POOL")
first="${POOL}/$(echo "$DATASETS" | awk '{print $1}' | cut -d/ -f2-)"
last_snap=$(zfs list -H -t snapshot -o name -s creation "$first" | tail -1 | cut -d@ -f2)
mins=$(( ($(date +%s) - start) / 60 ))

date +%s > "$STATE_DIR/last_success"
cleanup_export
trap - ERR

notify "$TITLE: OK" "Kopia ${WHAT} w ${mins} min (${used}wolne ${free}, pool ${health}${scrub_msg}, bad sectors: ${pending:-?}). Ostatni snapshot: ${last_snap}. Mozesz odlaczyc dysk."
