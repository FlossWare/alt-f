# nas-01 flash-day runbook (DNS-320 rev-A) — kexec edition, review-rev 2

Status: firmware built + QEMU-smoke-tested (2026-11-28); kexec mechanism
verified live (load rc=0, clean unload). Board rev confirmed from
`/proc/device-tree/model` = `D-Link DNS-320-rev-Ax NAS`. No serial adapter.

This revision applies the ce-review-review findings (two review groups,
converged): clean md0 handoff, read-only enforcement, integrity checks,
honest residual-risk language.

**Array facts** (verified live): /dev/md0 is **linear** (sdb2+sda2, 3.9TB,
no mirror) — no md resync on reassembly; the exposure on a dirty shutdown
is ext4 journal replay (normally safe, but avoid volunteering). The chroot
and all data live on md0.

## Staged artifacts

- On nas-01 (chroot): `/root/kexec-test/{zImage, kirkwood-dns320-a.dtb,
  rootfs.arm.sqall.xz}`
- On aio-01: `/exports/backups/firmware/alt-f-20261128/` — flash
  `Alt-F-1.1RC1-DNS-320-rev-Ax.bin` (+ .sha1), same zImage/rootfs/DTB,
  uImage/urootfs TFTP pair. The .bin was built by the same mkfw run from
  the same zImage and rootfs.arm.sqall.xz tested below (same content,
  different packaging: U-Boot uImage from NAND vs kexec handoff).

## Step 0 — integrity checks (point of use)

On nas-01 (chroot, port 22) and again before Step 3:

    cd /root/kexec-test
    # compare against aio-01's copies - must be identical
    rsync -anc aio-01:/exports/backups/firmware/alt-f-20261128/{zImage,kirkwood-dns320-a.dtb,rootfs.arm.sqall.xz} . && echo VERIFIED

Do not proceed on any difference.

## Step 1 — clean handoff, then kexec (from the ALT-F side, port 2222)

The chroot lives on md0, so the shutdown sequence must run from the Alt-F
side (`ssh -p 2222 root@nas-01`, password auth). Every command below runs
there unless noted.

    # 1. Stage kexec + libs + boot files to tmpfs BEFORE stopping anything
    cp /mnt/md0/debian/usr/sbin/kexec /tmp/
    cp /mnt/md0/debian/lib/ld-linux.so.3 /mnt/md0/debian/lib/arm-linux-gnueabi/libc.so.6 /tmp/
    mkdir -p /tmp/kfiles
    cp /mnt/md0/debian/root/kexec-test/zImage \
       /mnt/md0/debian/root/kexec-test/kirkwood-dns320-a.dtb \
       /mnt/md0/debian/root/kexec-test/rootfs.arm.sqall.xz /tmp/kfiles/

    # 2. Stop the chroot cleanly (releases the binds it created)
    /mnt/md0/alt-f/etc/init.d/debian.sh stop

    # 3. Release md0 - confirm nothing holds it
    umount /mnt/md0
    grep -c "^/dev/md0" /proc/mounts   # must print 0
    # If umount fails: find the holder via /proc/mounts submounts and
    # stop more chroot services; do NOT force.

    # 4. Stop the array (linear; safe to stop when unmounted)
    mdadm --stop /dev/md0
    cat /proc/mdstat                   # must show no md0

    # 5. kexec: gate -e on a verified load; start_ro keeps the test
    #    firmware from assembling md0 read-write
    LD_LIBRARY_PATH=/tmp /tmp/kexec -l /tmp/kfiles/zImage \
      --dtb=/tmp/kfiles/kirkwood-dns320-a.dtb \
      --initrd=/tmp/kfiles/rootfs.arm.sqall.xz \
      --command-line="console=ttyS0,115200 rdinit=/init panic=10 md_mod.start_ro=1" \
      || { echo "KEXEC LOAD FAILED"; exit 1; }
    test "$(cat /sys/kernel/kexec_loaded)" = "1" || exit 1
    sync
    LD_LIBRARY_PATH=/tmp /tmp/kexec -e

## Step 2 — verify the test firmware over the network

The box switches instantly. No console output without serial — judge via
the network. The new firmware comes up on Alt-F defaults (likely
192.168.1.36, the stock D-Link default, or DHCP — check admin-ap's
leases; ARP-sweep 192.168.1.0/24 if needed).

- **Failure criterion:** if the web UI is not reachable within 10 minutes,
  treat the test as failed.
- Web UI reachable; board detected as DNS-320 rev-A (not "Unknown")
- Disks visible (sata_mv); md0 either NOT assembled (start_ro) or
  assembled read-only — confirm in /proc/mdstat before anything else
- eth0 up, dropbear available
- **Do not write to the disks.** The production array stays untouched.

### Leaving the test firmware

If the box is reachable: shut down cleanly from its UI/power button —
prefer any clean path over pulling power. Power-cycle only as fallback;
if you must, note that md0 (if assembled ro) takes a dirty shutdown of
*read-only* media, which is harmless; an rw assembly would not be.

Power cycle → old Alt-F 4.4.86 boots from untouched NAND. Repeatable.

## Step 3 — flash (only after step 2 passes)

Back in the old firmware, verify then flash:

    # integrity at point of use (on the machine you upload from)
    sha1sum -c Alt-F-1.1RC1-DNS-320-rev-Ax.bin.sha1

Flash via the running Alt-F's web UI firmware upgrade page (upstream-
documented normal path; the page also flashes vendor firmware, so
downgrade back is possible the same way).

**Honest risk statement:** step 2 proved the kernel, DTB, and rootfs
*content* boot on this hardware — via kexec. The flash adds a different
boot path (U-Boot loading a packaged .bin from NAND partitions) and the
flash write itself. Those are the residual risks; they are small but
not zero, and a failed flash leaves recovery to U-Boot (serial).

## Step 4 — post-flash verification

- rcS board detection + services start
- **`fsck -n` the array (read-only check) before resuming services**;
  spot-check known files on /mnt/md0
- Debian trixie chroot via USER_SCRIPT chain (/mnt/md0/alt-f tree
  survives the flash — disk contents are not rewritten by firmware)
- DNS/rsync/mail forwarders functioning
- NFSv4 export works (the feature that started this fork: NFSD_V4=y)

## Bricked-box recovery (last resort)

A failed *flash* (not the kexec test) that prevents boot leaves stock
U-Boot in NAND (never touched by any of this). Its no-serial recovery
options are unverified for this box (reset-button TFTP mode may exist).
The validation ladder above makes this scenario unlikely.
