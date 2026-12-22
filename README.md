# zfs-usb-backup

Plug in a USB disk and it backs up ZFS datasets on its own: imports the encrypted pool, replicates with syncoid,
prunes old snapshots, scrubs periodically, then exports the pool and detaches the disk so it can be unplugged.
Optional start/finish/error notifications through a Home Assistant webhook.

For Debian/Proxmox with ZFS. Comments and messages are in Polish.

## Setup

1. As root, run `bash install.sh`. The first run only creates `/etc/usb-backup.conf`.
2. Map USB pools to datasets in that file, then run `bash install.sh` again. It generates the encryption key.
   **Save the key in a password manager: without it the backup cannot be read.**
3. Create `/etc/sanoid/sanoid.conf` and `/etc/sanoid/usb/sanoid.conf` from the `.example` files, then
   `systemctl enable --now sanoid.timer`.
4. Prepare the disk. **This erases it**; check the device name first:

```bash
zpool create -O encryption=aes-256-gcm -O keyformat=passphrase -O keylocation=file:///root/.usbbackup.key \
  -O compression=lz4 -O mountpoint=none usbbackup /dev/disk/by-id/usb-YOUR_DISK
zpool export usbbackup
```

`tank/a/b` is copied to `usbbackup/a/b`; for nested datasets create the parent (`usbbackup/a`) first.

## Use

Plug the disk in. Logs: `journalctl -u usb-backup@usbbackup`. Manual run: `systemctl start usb-backup@usbbackup`.
Run `touch /run/usb-backup.pause` to plug the disk in without starting a backup.

Test a restore before relying on it.
