# FlossWare/alt-f

Fork of [Alt-F](https://sourceforge.net/projects/alt-f/) — firmware for the
D-Link DNS-320 (Marvell Kirkwood 88F6281, ARMv5, 128 MB) — adopted by
FlossWare on 2026-11-27 after upstream went dormant (SVN r3935, 2024-06-30).

## Baseline

- Imported from SVN r3935 (`trunk/alt-f`), converted to git
- First delta over upstream: `CONFIG_NFSD_V4=y` in
  `local/dns325/linux-4.14.268.config` (upstream ships v3-only NFS)
- Phase-1 build target: kernel **4.14.268** (upstream's newest supported),
  buildroot 2019.02.8, uclibc — buildable in a Debian 11 (bullseye) chroot
  (the 2019 host tools do not compile against glibc >= 2.34)

## Roadmap

- **Phase 1 (in flight):** build 4.14.268 + NFSD_V4 in the fleet-builder VM,
  flash on nas-01 (maintenance window), validate
- **Phase 2 (fork proper):** rebase onto modern buildroot + kernel 6.x LTS
  using the mainline `kirkwood-dns320` DTS; replace aufs with mainline
  overlayfs; evaluate musl over uclibc-ng

## Maintenance surface (what we own after Phase 2)

| Component | Source | Burden |
|---|---|---|
| Kernel LTS + kirkwood config | mainline (DNS-320 DTS is upstream) | low — point releases; watch kirkwood deprecation |
| Board delta (fan/LEDs/buttons/NAND) | mostly in mainline DTS | low — verify per LTS |
| Overlay root | mainline overlayfs (drops aufs) | none — that's the point |
| libc | musl (or uclibc-ng if staying) | low (musl) / medium (uclibc-ng is also semi-dormant) |
| buildroot | yearly releases | routine bumps |
| Alt-F userland (web UI, pkg glue, init) | this fork | the real work — it's ours alone |
| U-Boot | stock on-box (rarely needs touching) | avoid unless forced |

See also: [embedded-bootstrap](https://github.com/FlossWare/embedded-bootstrap)
(the chroot framework this firmware hosts) and
[sfloess/home-network](https://github.com/sfloess/home-network) (fleet configs).

## Architecture: bases are peers, layers are ours

The fleet's firmware strategy, of which this repo is one component:

```
┌─ OUR LAYERS ─── Entware + embedded-bootstrap + Debian chroot  (same everywhere)
├─ BASE ───────── chosen per box:
│    • FlossWare base (this repo)  → boxes nobody else supports (DNS-320)
│    • OpenWrt                      → boxes it supports (WNDR3700v4/admin-ap)
│    • DD-WRT                       → boxes locked to wireless blobs (EA6300, R9000)
└─ HARDWARE
```

Bases are peers, not stackable — OpenWrt and this tree are alternatives at
the same layer, and the choice per box is "who maintains the board support."
What stacks on ALL of them is the same Entware + bootstrap + chroot contract.

This tree's buildroot already has the per-board structure (`local/<board>/`);
new boxes we adopt land there. admin-ap is deliberately NOT a target here —
OpenWrt already is its base (see sfloess/home-network issue #36).
