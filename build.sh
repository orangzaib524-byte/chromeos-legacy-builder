#!/bin/bash
set -e

RECOVERY_BIN="$1"
OUTPUT_IMG="ChromeOS-Legacy-SSE41.img"

echo "1. Creating 8GB blank disk image..."
dd if=/dev/zero of="$OUTPUT_IMG" bs=1M count=8192 status=progress

echo "2. Setting up MBR + GPT hybrid or Legacy Boot partitions..."
parted -s "$OUTPUT_IMG" mklabel msdos
parted -s "$OUTPUT_IMG" mkpart primary ext4 1MiB 512MiB
parted -s "$OUTPUT_IMG" set 1 boot on
parted -s "$OUTPUT_IMG" mkpart primary ext4 512MiB 4500MiB
parted -s "$OUTPUT_IMG" mkpart primary ext4 4500MiB 100%

LOOP_OUT=$(losetup -fP --show "$OUTPUT_IMG")
LOOP_SRC=$(losetup -fP --show "$RECOVERY_BIN")

mkfs.ext4 -F "${LOOP_OUT}p1"
mkfs.ext4 -F "${LOOP_OUT}p2"
mkfs.ext4 -F "${LOOP_OUT}p3"

mkdir -p /mnt/boot /mnt/root /mnt/src_root
mount "${LOOP_OUT}p1" /mnt/boot
mount "${LOOP_OUT}p2" /mnt/root
mount -o ro "${LOOP_SRC}p3" /mnt/src_root

echo "3. Copying ChromeOS ROOT-A filesystem..."
cp -a /mnt/src_root/* /mnt/root/

echo "4. Injecting Legacy Kernel (4.19) & Modules for SSE4.1 / GL960..."
cp /boot/vmlinuz-* /mnt/boot/vmlinuz
cp /boot/initrd.img-* /mnt/boot/initrd.img
rm -rf /mnt/root/lib/modules/*
cp -a /lib/modules/* /mnt/root/lib/modules/

echo "5. Installing Legacy GRUB (i386-pc)..."
grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP_OUT"

cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=3
set default=0

menuentry "ChromeOS 70-75 Legacy (SSE4.1)" {
    linux /vmlinuz root=/dev/sda2 rw rootwait init=/sbin/init chromeos_startup.skip_hw_check=1 i915.modeset=1
    initrd /initrd.img
}
EOF

echo "6. Cleaning up..."
umount /mnt/boot /mnt/root /mnt/src_root
losetup -d "$LOOP_OUT" "$LOOP_SRC"
echo "Done! $OUTPUT_IMG is ready."
