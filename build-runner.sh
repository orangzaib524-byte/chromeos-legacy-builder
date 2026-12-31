#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy.img"

# 1. Initramfs pack karein (Kernel 4.19 modules ke saath)
mkdir -p initrd_root/{bin,sbin,etc,proc,sys,dev,lib,mnt,newroot}
cp /bin/busybox initrd_root/bin/
for cmd in sh mount umount losetup mkdir cp sleep switch_root echo; do
    ln -s busybox initrd_root/bin/$cmd
done
cp -a /lib/modules/* initrd_root/lib/modules/
cp init initrd_root/init
chmod +x initrd_root/init

(cd initrd_root && find . | cpio -H newc -o | gzip -9 > ../initramfs.img)

# 2. 10GB Bootable Disk Image banayein (MBR Legacy BIOS)
dd if=/dev/zero of="$RUNNER_IMG" bs=1M count=10240 status=progress
parted -s "$RUNNER_IMG" mklabel msdos
parted -s "$RUNNER_IMG" mkpart primary ext4 1MiB 512MiB
parted -s "$RUNNER_IMG" set 1 boot on
parted -s "$RUNNER_IMG" mkpart primary ext4 512MiB 100%

LOOP=$(losetup -fP --show "$RUNNER_IMG")
mkfs.ext4 -F -L "RUNNER_BOOT" "${LOOP}p1"
mkfs.ext4 -F -L "RUNNER_DATA" "${LOOP}p2"

mkdir -p /mnt/boot
mount "${LOOP}p1" /mnt/boot

# 3. Kernel aur Initramfs copy karein
cp /boot/vmlinuz-* /mnt/boot/vmlinuz
cp initramfs.img /mnt/boot/initramfs.img

# 4. Legacy GRUB install karein
grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP"
cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=3
set default=0

menuentry "ChromeOS Runner (Legacy BIOS + SSE4.1)" {
    linux /vmlinuz rw rootwait loglevel=3 i915.modeset=1
    initrd /initramfs.img
}
EOF

umount /mnt/boot
losetup -d "$LOOP"
echo "Runner Image Ready: $RUNNER_IMG"
