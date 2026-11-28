# nas-01 flash-day runbook (DNS-320 rev-A)

Everything staged; nothing below touches the box until executed at the bench.
Status: firmware built + QEMU-smoke-tested (2026-11-28). Board rev confirmed
from `/proc/device-tree/model` = `D-Link DNS-320-rev-Ax NAS`.

## Staged artifacts (aio-01:/exports/backups/firmware/alt-f-20261128/)

| File | Purpose |
|---|---|
| `Alt-F-1.1RC1-DNS-320-rev-Ax.bin` | Flash image (69,183,147 bytes, sha1 beside it) |
| `uImage` | TFTP kernel (zImage + kirkwood-dns320-a.dtb appended, mkimage-wrapped, load 0x00008000) |
| `urootfs` | TFTP initrd (rootfs.arm.sqall.xz, mkimage ramdisk, load 0x00800000) |

## Bench prerequisites

1. USB-TTL serial adapter, 115200 8N1, wired to the DNS-320 console header
   (case open). This is the only way to talk to U-Boot.
2. TFTP server on the LAN serving the two files above (e.g. tftpd-hpa on
   aio-01 with /srv/tftp = the staged dir).
3. Physical access — power cycle is the rollback at every step.

## Step 1 — TFTP RAM boot (zero risk, nothing flashed)

At the U-Boot prompt (interrupt autoboot on serial):

    setenv ipaddr 192.168.1.8        # nas-01's IP
    setenv serverip 192.168.1.15     # aio-01 (or wherever tftpd runs)
    tftpboot 0x00008000 uImage
    tftpboot 0x00800000 urootfs
    bootm 0x00008000 0x00800000

Verify in the booted system (serial console):
- `Board:` detected as DNS-320 rev-A (not "Unknown")
- dmesg: SATA disks on sata_mv, NAND mtd partitions, eth0 (mv643xx_eth)
- Networking up (set ipaddr manually if rcS's fixed-IP doesn't match)

If anything fails: power cycle — the running Alt-F 4.4.86 is untouched.

## Step 2 — Flash (only after step 1 passes)

Use Alt-F's own web UI firmware upload or the dns323-fw/flash tool per
upstream docs, with the .bin above. Keep serial connected through first
boot of the new firmware.

## Step 3 — Post-flash verification

- rcS board detection + services start
- Debian trixie chroot via USER_SCRIPT chain (the /mnt/md0/alt-f tree is
  untouched by the firmware flash — disk contents survive)
- DNS/rsync/mail forwarders still functioning
- NFSv4 export works (the feature that started this fork: NFSD_V4=y)

## Rollback

Before flashing: nothing to roll back (RAM boot). After flashing, if the
new firmware is bad: stock U-Boot (in NAND, never touched) can TFTP-recover,
or re-flash the old 4.4.86 image the same way.
