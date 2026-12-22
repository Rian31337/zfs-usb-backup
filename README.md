# zfs-usb-backup

Plug in a USB disk, get an encrypted ZFS backup, unplug it. No commands needed.

```mermaid
flowchart LR
    A[Plug in disk] --> B[Import and unlock pool] --> C[Replicate with syncoid]
    C --> D[Prune old snapshots] --> E[Scrub if due] --> F[Export and detach] --> G[Safe to unplug]
```

## Features

- Starts by itself through udev and systemd
- Incremental, encrypted copies of ZFS datasets
- Several disks, each with its own set of datasets
- Separate snapshot retention on the server and on the USB disk
- Scrub every 60 days by default
- Optional notifications through a Home Assistant webhook

## Requirements

Debian or Proxmox with ZFS, root access, and a USB disk you can erase.
`install.sh` installs sanoid/syncoid, smartmontools, curl and openssl.

## Setup

1. Get the code and create the config (as root):

   ```bash
   git clone https://github.com/Rian31337/zfs-usb-backup.git
   cd zfs-usb-backup
   bash install.sh                 # first run only creates the config
   nano /etc/usb-backup.conf       # map USB pools to datasets
   bash install.sh                 # second run installs everything
   ```

2. **Save the key** `/root/.usbbackup.key` in a password manager. Without it the backup cannot be read.

3. Set up snapshots. If you already use sanoid, merge the examples into your config instead of copying:

   ```bash
   cp -n sanoid.conf.example /etc/sanoid/sanoid.conf
   cp -n sanoid-usb.conf.example /etc/sanoid/usb/sanoid.conf
   # edit both files to match your datasets
   systemctl enable --now sanoid.timer
   ```

4. Prepare the disk:

   > [!CAUTION]
   > This **erases the disk**. Check the device name first.

   ```bash
   zpool create -O encryption=aes-256-gcm -O keyformat=passphrase -O keylocation=file:///root/.usbbackup.key \
     -O compression=lz4 -O mountpoint=none usbbackup /dev/disk/by-id/usb-YOUR_DISK
   zpool export usbbackup
   ```

`tank/a/b` is copied to `usbbackup/a/b`. For nested datasets create the parent (`usbbackup/a`) first.
Run `install.sh` again whenever you add or rename a pool.

## Usage

| Task | Command |
|---|---|
| Back up | plug the disk in |
| Start by hand | `systemctl start usb-backup@usbbackup` |
| Read the log | `journalctl -u usb-backup@usbbackup` |
| Plug in without a backup | `touch /run/usb-backup.pause` first, delete it afterwards |

## Status and limitations

Adapted from a private homelab setup. To make it public, fixed pool and dataset names were moved to a config file
and the installer was rewritten.

**Tested:** shell syntax and ShellCheck only.

**Not tested in this public version:**
- `install.sh` and the generated udev rule
- a backup to a real disk, and the `zpool create` command above
- restoring data

Try it with unimportant data first, and test a restore before relying on it.

**Not done:**
- There is no restore script or restore guide.
- There is no uninstall script.
- There are no automated tests or CI in the repo.
- Child datasets are not copied recursively; list each one in the config.
- Comments and messages are in Polish only.

## License

No license has been chosen yet, so all rights are reserved for now.
