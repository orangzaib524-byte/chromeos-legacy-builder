#!/bin/bash
set -e

RUNNER_IMG="ChromeOS-Runner-SSE41-Legacy-v3.9.img"
KVER=$(ls /lib/modules | grep generic | head -n 1)

echo "Using Desktop Generic Kernel: $KVER"

# 1. Initramfs banayein (BusyBox + All Required Libraries taake Kernel Panic kabhi na aaye!)
rm -rf initrd_root initramfs.img
mkdir -p initrd_root/{bin,sbin,etc,proc,sys,dev,lib,lib64,lib/modules,lib/firmware,mnt,newroot}

cp -L /bin/busybox initrd_root/bin/busybox
# Agar busybox dynamic ho to uski libraries bhi copy karein
ldd /bin/busybox 2>/dev/null | grep -o '/[^ ]*' | while read -r lib; do
    mkdir -p "initrd_root$(dirname "$lib")"
    cp -Ln "$lib" "initrd_root$lib" 2>/dev/null || true
done

for cmd in sh ash mount umount losetup mkdir cp sleep switch_root echo touch cat cut grep modprobe depmod seq ls blockdev sed mknod; do
    ln -sf busybox initrd_root/bin/$cmd
done
ln -sf /bin/busybox initrd_root/sbin/init

cp -a "/lib/modules/$KVER" initrd_root/lib/modules/
depmod -b initrd_root "$KVER"

for fw in i915 ath9k ath10k rtl_nic iwlwifi*; do
    cp -a /lib/firmware/$fw initrd_root/lib/firmware/ 2>/dev/null || true
done

# Windows CRLF (\r) saaf karein
cp init initrd_root/init
sed -i 's/\r$//' initrd_root/init
chmod 755 initrd_root/init

(cd initrd_root && find . | cpio -H newc -o | gzip -9 > ../initramfs.img)

# 2. 12GB Bootable Runner Disk Image banayein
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

menuentry "1. ChromeOS Cyan Runner v3.9 (Intel Graphics - Recommended)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init i915.modeset=1 cros_legacy console=tty0
    initrd /initramfs.img
}

menuentry "2. ChromeOS Cyan Runner v3.9 (Safe Graphics / No Black Screen)" {
    set gfxpayload=text
    linux /vmlinuz rw rootwait rdinit=/init nomodeset cros_legacy console=tty0
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot
losetup -d "$LOOP"
echo "100% Ultimate Runner v3.9 Ready: $RUNNER_IMG"
