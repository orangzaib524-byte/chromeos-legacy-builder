#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy-v4.0.img"
KVER=$(ls /lib/modules | grep generic | head -n 1)

echo "Using Official mkinitramfs with Desktop Generic Kernel: $KVER"

# 1. Official Ubuntu initramfs banayein (Force GZIP format taake zcat 100% unpack kare!)
rm -rf /tmp/initrd_work /tmp/base_initrd.img initramfs.img
mkdir -p /tmp/initrd_work /tmp/initramfs_conf
echo "COMPRESS=gzip" > /tmp/initramfs_conf/initramfs.conf
cp /etc/initramfs-tools/modules /tmp/initramfs_conf/ 2>/dev/null || true

mkinitramfs -d /tmp/initramfs_conf -o /tmp/base_initrd.img "$KVER"

# Base initramfs ko unpack kar ke apna custom /init aur kernel modules dalein
cd /tmp/initrd_work
zcat /tmp/base_initrd.img | cpio -idmv >/dev/null 2>&1

# Apna custom init script lagayein (CRLF clean ke saath)
cp "$GITHUB_WORKSPACE/init" /tmp/initrd_work/init
sed -i 's/\r$//' /tmp/initrd_work/init
chmod 755 /tmp/initrd_work/init

# Tamam USB, SATA, EXT4, Loop aur Overlay modules shamil karein
mkdir -p "/tmp/initrd_work/lib/modules/$KVER"
cp -a "/lib/modules/$KVER"/* "/tmp/initrd_work/lib/modules/$KVER/"
depmod -b /tmp/initrd_work "$KVER"

# Wi-Fi aur Intel Graphics firmware copy karein
mkdir -p /tmp/initrd_work/lib/firmware
for fw in i915 ath9k ath10k rtl_nic iwlwifi*; do
    cp -a /lib/firmware/$fw /tmp/initrd_work/lib/firmware/ 2>/dev/null || true
done

# Wapas pack karein
find . | cpio -H newc -o | gzip -9 > "$GITHUB_WORKSPACE/initramfs.img"
cd "$GITHUB_WORKSPACE"

# 2. 12GB Bootable Runner Disk Image banayein (BOOT=EXT4, DATA=EXT4, STATE=EXT4)
dd if=/dev/zero of="$RUNNER_IMG" bs=1M count=12288 status=progress
parted -s "$RUNNER_IMG" mklabel msdos
parted -s "$RUNNER_IMG" mkpart primary ext4 1MiB 512MiB
parted -s "$RUNNER_IMG" set 1 boot on
parted -s "$RUNNER_IMG" mkpart primary ext4 512MiB 5632MiB
parted -s "$RUNNER_IMG" mkpart primary ext4 5632MiB 100%

LOOP=$(losetup -fP --show "$RUNNER_IMG")
mkfs.ext4 -F -L "RUNNER_BOOT" "${LOOP}p1"
mkfs.ext4 -F -L "RUNNER_DATA" "${LOOP}p2"
mkfs.ext4 -F -L "STATE" "${LOOP}p3"

mkdir -p /mnt/boot
mount "${LOOP}p1" /mnt/boot

cp "/boot/vmlinuz-$KVER" /mnt/boot/vmlinuz
cp initramfs.img /mnt/boot/initramfs.img

grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP"
cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=3
set default=0

menuentry "1. ChromeOS Cyan Runner v4.0 (Intel Graphics - Recommended)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init i915.modeset=1 cros_legacy console=tty0
    initrd /initramfs.img
}

menuentry "2. ChromeOS Cyan Runner v4.0 (Safe Graphics / No Black Screen)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init nomodeset cros_legacy console=tty0
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot
losetup -d "$LOOP"
echo "100% Official mkinitramfs Runner v4.0 Ready: $RUNNER_IMG"
