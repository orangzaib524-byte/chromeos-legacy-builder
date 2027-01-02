#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy-v6.8.img"
KVER=$(ls /lib/modules | grep generic | head -n 1)

echo "Building Runner v6.8 with Desktop Kernel & Mesa Soft3D: $KVER"

rm -rf /tmp/initrd_work /tmp/final_initrd /tmp/base_initrd.img initramfs.img
mkdir -p /tmp/initrd_work /tmp/final_initrd

sed -i 's/^MODULES=.*/MODULES=dep/' /etc/initramfs-tools/initramfs.conf
sed -i 's/^COMPRESS=.*/COMPRESS=gzip/' /etc/initramfs-tools/initramfs.conf
mkinitramfs -o /tmp/base_initrd.img "$KVER"

unmkinitramfs /tmp/base_initrd.img /tmp/initrd_work
[ -d /tmp/initrd_work/main ] && cp -a /tmp/initrd_work/main/* /tmp/final_initrd/
[ ! -d /tmp/initrd_work/main ] && cp -a /tmp/initrd_work/* /tmp/final_initrd/

cd /tmp/final_initrd

mkdir -p "./lib/modules/$KVER/kernel"
for sub in drivers/usb drivers/hid drivers/ata drivers/scsi drivers/block fs/ext2 fs/ext4 fs/jbd2 fs/mbcache.ko fs/overlayfs crypto; do
    if [ -e "/lib/modules/$KVER/kernel/$sub" ]; then
        mkdir -p "./lib/modules/$KVER/kernel/$(dirname "$sub")"
        cp -a "/lib/modules/$KVER/kernel/$sub" "./lib/modules/$KVER/kernel/$(dirname "$sub")/"
    fi
done
cp -a "/lib/modules/$KVER"/modules.* "./lib/modules/$KVER/" 2>/dev/null || true
depmod -b . "$KVER"

cp "$GITHUB_WORKSPACE/init" ./init
sed -i 's/\r$//' ./init
chmod 755 ./init

find . | cpio -H newc -o | gzip -9 > "$GITHUB_WORKSPACE/initramfs.img"
cd "$GITHUB_WORKSPACE"

dd if=/dev/zero of="$RUNNER_IMG" bs=1M count=12288 status=progress
parted -s "$RUNNER_IMG" mklabel msdos
parted -s "$RUNNER_IMG" mkpart primary ext4 1MiB 1024MiB
parted -s "$RUNNER_IMG" set 1 boot on
parted -s "$RUNNER_IMG" mkpart primary ext4 1024MiB 6144MiB
parted -s "$RUNNER_IMG" mkpart primary ext4 6144MiB 100%

LOOP=$(losetup -fP --show "$RUNNER_IMG")
mkfs.ext4 -F -L "RUNNER_BOOT" "${LOOP}p1"
mkfs.ext4 -F -L "RUNNER_DATA" "${LOOP}p2"
mkfs.ext4 -F -L "STATE" "${LOOP}p3"

mkdir -p /mnt/boot
mount "${LOOP}p1" /mnt/boot

cp "/boot/vmlinuz-$KVER" /mnt/boot/vmlinuz
cp initramfs.img /mnt/boot/initramfs.img

mkdir -p /mnt/boot/full_modules/modules /mnt/boot/full_modules/firmware /mnt/boot/full_modules/dri
cp -a "/lib/modules/$KVER" /mnt/boot/full_modules/modules/
for fw in i915 ath9k ath10k rtl_nic iwlwifi*; do
    cp -a /lib/firmware/$fw /mnt/boot/full_modules/firmware/ 2>/dev/null || true
done
cp -a /usr/lib/x86_64-linux-gnu/dri/*swrast*.so /mnt/boot/full_modules/dri/ 2>/dev/null || true

grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP"
cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=3
set default=0

menuentry "1. ChromeOS Legacy Runner v6.8 (Intel Graphics - Recommended)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init security=selinux selinux=1 enforcing=0 i915.modeset=1 cros_legacy console=tty0
    initrd /initramfs.img
}

menuentry "2. ChromeOS Legacy Runner v6.8 (Safe Graphics / No Black Screen)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init security=selinux selinux=1 enforcing=0 nomodeset cros_legacy console=tty0
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot
losetup -d "$LOOP"
echo "100% Mesa-Soft3D Runner v6.8 Ready: $RUNNER_IMG"
