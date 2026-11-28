# nas-01 flash-day runbook (DNS-320 rev-A) — no-serial kexec edition

Status: firmware built + QEMU-smoke-tested (2026-11-28); kexec mechanism
**verified live** on nas-01 (load rc=0, /sys/kernel/kexec_loaded=1, clean
unload). Board rev confirmed from `/proc/device-tree/model` =
`D-Link DNS-320-rev-Ax NAS`. No serial adapter required (none owned).

## Staged artifacts

- On nas-01 chroot: `/root/kexec-test/{zImage, kirkwood-dns320-a.dtb,
  rootfs.arm.sqall.xz}` (pulled from aio-01)
- On aio-01: `/exports/backups/firmware/alt-f-20261128/` (flash .bin +
  sha1, uImage/urootfs TFTP pair, all DTBs, rootfs images)

## Step 1 — kexec RAM boot (NAND untouched, power-cycle rollback)

From the nas-01 chroot (root@nas-01, port 22):

    # Clean-ish handoff: stop services, flush, unmount what we can
    # (kexec -e is not a clean shutdown; the new firmware's rcS will
    # fsck dirty filesystems - journal replay is safe but let's not
    # volunteer). At minimum: sync.
    sync
    kexec -l /root/kexec-test/zImage \
      --dtb=/root/kexec-test/kirkwood-dns320-a.dtb \
      --initrd=/root/kexec-test/rootfs.arm.sqall.xz \
      --command-line="console=ttyS0,115200 rdinit=/init panic=10"
    kexec -e

The box switches instantly to the new firmware. Note: no console output
without serial - judge success over the network.

## Step 2 — find and verify the new firmware

The new firmware comes up with Alt-F defaults (network config from rcS -
fixed IP or DHCP; check admin-ap's DHCP leases / scan the LAN). Alt-F
default address is likely 192.168.1.36 (stock D-Link default).

Verify:
- Web UI reachable; board detected as DNS-320 rev-A (not "Unknown")
- Disks visible (sata_mv): the RAID members; mdadm in base packages
  will assemble /dev/md0 - treat it READ-ONLY during the test
- eth0 up, dropbear available
- DO NOT let the test session write to /dev/md0 - the production
  chroot + data live there

If anything is wrong: power cycle. The old Alt-F 4.4.86 boots from
untouched NAND. Guaranteed rollback.

## Step 3 — flash (only after step 2 passes)

Reboot back into the old firmware (power cycle), then flash
`Alt-F-1.1RC1-DNS-320-rev-Ax.bin` via the running Alt-F's web UI
firmware upgrade page (the upstream-documented normal path; it also
flashes vendor firmware, so downgrade back is possible the same way).

Residual risk is flash-write corruption only - the firmware itself is
proven booting on this exact hardware by step 2.

## Step 4 — post-flash verification

- rcS board detection + services start
- Debian trixie chroot via USER_SCRIPT chain (/mnt/md0/alt-f tree
  survives the flash - disk contents are untouched by firmware)
- DNS/rsync/mail forwarders functioning
- NFSv4 export works (the feature that started this fork: NFSD_V4=y)

## Bricked-box recovery (last resort)

A failed *flash* (not the kexec test) that prevents boot leaves:
stock U-Boot in NAND (never touched by any of this). Its recovery
options without serial are unverified for this box (reset-button
TFTP mode may exist). The kexec path above makes this scenario
very unlikely - validate before flashing.
