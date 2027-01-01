#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy-v4.1.img"
KVER=$(ls /lib/modules | grep generic | head -n 1)

echo "Building Custom Runner v4.1 with Kernel: $KVER"

# 1. Official Ubuntu initramfs banayein aur early + main ko sahi tarah merge karein
rm -rf /tmp/initrd_work /tmp/final_initrd /tmp/base_initrd.img initramfs.img
mkdir -p /tmp/initrd_work /tmp/final_initrd

mkinitramfs -o /tmp/base_initrd.img "$KVER"
unmkinitramfs /tmp/base_initrd.img /tmp/initrd_work

# Early aur Main folders ko ek single root (/tmp/final_initrd) mein merge karein
[ -d /tmp/initrd_work/early ] && cp -a /tmp/initrd_work/early/* /tmp/final_initrd/
[ -d /tmp/initrd_work/main ] && cp -a /tmp/initrd_work/main/* /tmp/final_initrd/
[ ! -d /tmp/initrd_work/main ] && cp -a /tmp/initrd_work/* /tmp/final_initrd/

cd /tmp/final_initrd

# Apna custom init script lagayein (CRLF clean ke saath)
cp "$GITHUB_WORKSPACE/init" ./init
sed -i 's/\r$//' ./init
chmod 755 ./init

# Verify karein ke ./init root level par maujood hai
ls -la ./init

# Tamam USB, SATA, EXT4, Loop aur Overlay modules shamil karein
mkdir -p "./lib/modules/$KVER"
cp -a "/lib/modules/$KVER"/* "./lib/modules/$KVER/"
depmod -b . "$KVER"

# Wi-Fi aur Intel Graphics firmware copy karein
mkdir -p ./lib/firmware
for fw in i915 ath9k ath10k rtl_nic iwlwifi*; do
    cp -a /lib/firmware/$fw ./lib/firmware/ 2>/dev/null || true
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

menuentry "1. ChromeOS Cyan Runner v4.1 (Intel Graphics - Recommended)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init i915.modeset=1 cros_legacy console=tty0
    initrd /initramfs.img
}

menuentry "2. ChromeOS Cyan Runner v4.1 (Safe Graphics / No Black Screen)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init nomodeset cros_legacy console=tty0
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot
losetup -d "$LOOP"
echo "100% Custom Runner v4.1 Ready: $RUNNER_IMG"
