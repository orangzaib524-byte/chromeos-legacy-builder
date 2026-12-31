#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy-v3.1.img"

# 1. Initramfs banayein (Ubuntu 22.04 ka pure baseline x86_64 busybox-static — Zero AVX/AVX2!)
rm -rf initrd_root initramfs.img
mkdir -p initrd_root/{bin,sbin,etc,proc,sys,dev,lib/modules,lib/firmware,mnt,newroot}
cp /bin/busybox initrd_root/bin/
for cmd in sh mount umount losetup mkdir cp sleep switch_root echo touch cat cut grep; do
    ln -s busybox initrd_root/bin/$cmd
done

cp -a /lib/modules/* initrd_root/lib/modules/
for fw in i915 ath9k ath10k rtl_nic iwlwifi*; do
    cp -a /lib/firmware/$fw initrd_root/lib/firmware/ 2>/dev/null || true
done
cp init initrd_root/init
chmod +x initrd_root/init

(cd initrd_root && find . | cpio -H newc -o | gzip -9 > ../initramfs.img)

# 2. 12GB Bootable Runner Disk Image banayein (BOOT=EXT4, DATA=NTFS, STATE=EXT4)
dd if=/dev/zero of="$RUNNER_IMG" bs=1M count=12288 status=progress
parted -s "$RUNNER_IMG" mklabel msdos
parted -s "$RUNNER_IMG" mkpart primary ext4 1MiB 512MiB
parted -s "$RUNNER_IMG" set 1 boot on
parted -s "$RUNNER_IMG" mkpart primary ntfs 512MiB 5632MiB
parted -s "$RUNNER_IMG" mkpart primary ext4 5632MiB 100%

LOOP=$(losetup -fP --show "$RUNNER_IMG")
mkfs.ext4 -F -L "RUNNER_BOOT" "${LOOP}p1"
mkfs.ntfs -F -L "RUNNER_DATA" "${LOOP}p2"
mkfs.ext4 -F -L "STATE" "${LOOP}p3"

mkdir -p /mnt/boot
mount "${LOOP}p1" /mnt/boot

# 3. Kernel aur Initramfs copy karein
cp /boot/vmlinuz-* /mnt/boot/vmlinuz
cp initramfs.img /mnt/boot/initramfs.img

# 4. Legacy BIOS GRUB install karein (Serial Console first taake QEMU test log poora dikhaye)
grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP"
cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=3
set default=0

menuentry "1. ChromeOS Cyan Runner v3.1 (Intel Graphics - Recommended)" {
    linux /vmlinuz rw rootwait loglevel=3 i915.modeset=1 cros_legacy console=ttyS0 console=tty0
    initrd /initramfs.img
}

menuentry "2. ChromeOS Cyan Runner v3.1 (Safe Graphics / No Black Screen)" {
    linux /vmlinuz rw rootwait loglevel=3 nomodeset cros_legacy console=ttyS0 console=tty0
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot
losetup -d "$LOOP"
echo "100% Ultimate Runner v3.1 Ready: $RUNNER_IMG"
