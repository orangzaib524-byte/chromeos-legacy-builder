#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy-v2.1.img"

# 1. Initramfs banayein (Kernel modules + Wi-Fi/GPU Firmware ke saath)
rm -rf initrd_root initramfs.img
mkdir -p initrd_root/{bin,sbin,etc,proc,sys,dev,lib/modules,lib/firmware,mnt,newroot}
cp /bin/busybox initrd_root/bin/
for cmd in sh mount umount losetup mkdir cp sleep switch_root echo touch cat cut; do
    ln -s busybox initrd_root/bin/$cmd
done

cp -a /lib/modules/* initrd_root/lib/modules/
cp -a /lib/firmware/i915 initrd_root/lib/firmware/ 2>/dev/null || true
cp init initrd_root/init
chmod +x initrd_root/init

(cd initrd_root && find . | cpio -H newc -o | gzip -9 > ../initramfs.img)

# 2. 12GB Bootable Runner Disk Image banayein (BOOT + DATA + STATE)
dd if=/dev/zero of="$RUNNER_IMG" bs=1M count=12288 status=progress
parted -s "$RUNNER_IMG" mklabel msdos
parted -s "$RUNNER_IMG" mkpart primary ext4 1MiB 512MiB
parted -s "$RUNNER_IMG" set 1 boot on
parted -s "$RUNNER_IMG" mkpart primary ext4 512MiB 5120MiB
parted -s "$RUNNER_IMG" mkpart primary ext4 5120MiB 100%

LOOP=$(losetup -fP --show "$RUNNER_IMG")
mkfs.ext4 -F -L "RUNNER_BOOT" "${LOOP}p1"
mkfs.ext4 -F -L "RUNNER_DATA" "${LOOP}p2"
mkfs.ext4 -F -L "STATE" "${LOOP}p3"

mkdir -p /mnt/boot
mount "${LOOP}p1" /mnt/boot

# 3. Kernel aur Initramfs copy karein
cp /boot/vmlinuz-* /mnt/boot/vmlinuz
cp initramfs.img /mnt/boot/initramfs.img

# 4. Legacy BIOS GRUB install karein (Normal + Safe Graphics)
grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP"
cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=5
set default=0

menuentry "1. ChromeOS Cyan Runner (Intel Graphics - Recommended)" {
    linux /vmlinuz rw rootwait loglevel=3 i915.modeset=1 cros_legacy
    initrd /initramfs.img
}

menuentry "2. ChromeOS Cyan Runner (Safe Graphics / No Black Screen)" {
    linux /vmlinuz rw rootwait loglevel=3 nomodeset cros_legacy
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot
losetup -d "$LOOP"
echo "100% Standalone Runner Ready: $RUNNER_IMG"
