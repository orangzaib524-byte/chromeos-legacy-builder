#!/bin/bash
set -e

FINAL_IMG="ChromeOS-r75-Cyan-SSE41-v2.img"

# 1. Initramfs banayein (Kernel 4.19.325 ke saath)
rm -rf initrd_root initramfs.img
mkdir -p initrd_root/{bin,sbin,etc,proc,sys,dev,lib/modules,mnt,newroot}
cp /bin/busybox initrd_root/bin/
for cmd in sh mount umount losetup mkdir cp sleep switch_root echo touch cat; do
    ln -s busybox initrd_root/bin/$cmd
done
cp -a /lib/modules/4.19.325* initrd_root/lib/modules/
cp init initrd_root/init
chmod +x initrd_root/init

(cd initrd_root && find . | cpio -H newc -o | gzip -9 > ../initramfs.img)

# 2. 14GB Bootable Disk Image banayein (BOOT + DATA + STATE)
dd if=/dev/zero of="$FINAL_IMG" bs=1M count=14336 status=progress
parted -s "$FINAL_IMG" mklabel msdos
parted -s "$FINAL_IMG" mkpart primary ext4 1MiB 512MiB
parted -s "$FINAL_IMG" set 1 boot on
parted -s "$FINAL_IMG" mkpart primary ext4 512MiB 4608MiB
parted -s "$FINAL_IMG" mkpart primary ext4 4608MiB 100%

LOOP=$(losetup -fP --show "$FINAL_IMG")
mkfs.ext4 -F -L "RUNNER_BOOT" "${LOOP}p1"
mkfs.ext4 -F -L "RUNNER_DATA" "${LOOP}p2"
mkfs.ext4 -F -L "STATE" "${LOOP}p3"

mkdir -p /mnt/boot /mnt/data
mount "${LOOP}p1" /mnt/boot
mount "${LOOP}p2" /mnt/data

# 3. Kernel, Initramfs aur ChromeOS Recovery copy karein
cp /boot/vmlinuz-4.19.325* /mnt/boot/vmlinuz
cp initramfs.img /mnt/boot/initramfs.img
cp chromeos.bin /mnt/data/chromeos.bin

# 4. Legacy GRUB install karein
grub-install --target=i386-pc --boot-directory=/mnt/boot "$LOOP"
cat << 'EOF' > /mnt/boot/grub/grub.cfg
set timeout=3
set default=0

menuentry "ChromeOS r75 Cyan (Legacy BIOS + SSE4.1 v2.0)" {
    linux /vmlinuz rw rootwait loglevel=3 i915.modeset=1 cros_legacy
    initrd /initramfs.img
}
EOF

sync
umount /mnt/boot /mnt/data
losetup -d "$LOOP"
echo "100% Complete: $FINAL_IMG"
