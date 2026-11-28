#!/bin/bash
# QEMU smoke test for Alt-F firmware images
# Usage: ./tools/qemu-test.sh [board] — defaults to dns325
# Requires: qemu-system-arm, the built firmware image
# NOTE: ZIMAGE must be built with local/qemu/linux-4.14.268.config
# (vexpress enabled) - the production kirkwood zImage has no vexpress
# support and cannot boot under QEMU. Pass ZIMAGE=/path/to/qemu-zImage
# ROOTFS defaults to the built sqall initramfs, passed as -initrd
# (on real hardware U-Boot loads it from flash).
# Exits 0 if boot markers found, 1 otherwise

set -u
BOARD="${1:-dns325}"
BLDDIR="${BLDDIR:-$(pwd)/build}"
DESTD="$BLDDIR/binaries/$BOARD"
ZIMAGE="$DESTD/zImage"
ROOTFS="$DESTD/rootfs.arm.sqall.xz"
LOG="/tmp/alt-f-qemu-test.log"
TIMEOUT="${QEMU_TIMEOUT:-120}"

if ! command -v qemu-system-arm >/dev/null 2>&1; then
    echo "ERROR: qemu-system-arm not installed"
    exit 2
fi

if [ ! -f "$ZIMAGE" ]; then
    echo "ERROR: $ZIMAGE not found — build the firmware first"
    exit 2
fi

echo "Testing: $ZIMAGE"
echo "Log: $LOG"

# Boot in QEMU, capture serial output, look for boot markers
# The kernel is built with CONFIG_ARM_APPENDED_DTB=y (matching the
# production mkfw flow), so it IGNORES the bootloader-provided DTB -
# append a vexpress DTB to the zImage or the kernel dies silently.
DTB="${DTB:-$(dirname "$ZIMAGE")/vexpress-v2p-ca9.dtb}"
ZIMAGE_DTB="$ZIMAGE-dtb"
cat "$ZIMAGE" "$DTB" > "$ZIMAGE_DTB" 2>/dev/null || { echo "ERROR: no DTB at $DTB (build with: make dtbs)"; exit 2; }

timeout $TIMEOUT qemu-system-arm \
    -M vexpress-a9 \
    -kernel "$ZIMAGE_DTB" \
    -initrd "$ROOTFS" \
    -append "console=ttyAMA0 rdinit=/init panic=10" \
    -nographic -no-reboot \
    -net nic -net user,hostfwd=tcp::2222-:22 \
    > "$LOG" 2>&1 &
QPID=$!

# Wait for markers or timeout
MARKERS=("pre-init started" "Alt-F" "Boot completed" "Starting services")
FOUND=0
for i in $(seq 1 $((TIMEOUT / 5))); do
    sleep 5
    if ! kill -0 $QPID 2>/dev/null; then break; fi
    for m in "${MARKERS[@]}"; do
        if grep -q "$m" "$LOG" 2>/dev/null; then
            echo "PASS: found boot marker: '$m' (after $((i*5))s)"
            FOUND=1
            break 2
        fi
    done
    # Check for kernel panic
    if grep -q "Kernel panic" "$LOG" 2>/dev/null; then
        echo "FAIL: Kernel panic detected"
        kill $QPID 2>/dev/null
        tail -20 "$LOG"
        exit 1
    fi
done

kill $QPID 2>/dev/null

if [ $FOUND -eq 1 ]; then
    echo "=== SMOKE TEST PASSED ==="
    exit 0
else
    echo "=== SMOKE TEST FAILED (no boot marker within ${TIMEOUT}s) ==="
    tail -30 "$LOG"
    exit 1
fi
