#!/usr/bin/env bash
# Remix the Ubuntu 22.04 Desktop ISO: install/remove packages, run customize.sh, repack.
set -euo pipefail

SERIES="${UBUNTU_SERIES:-22.04}"
REMIX_NAME="${REMIX_NAME:-MyRemix}"
ROOT="$PWD"
WORK="$ROOT/work"
OUT="$ROOT/out"
mkdir -p "$WORK" "$OUT"
cd "$WORK"

cleanup() {
  for m in dev/pts dev proc sys run; do
    sudo umount -lf "chroot/$m" 2>/dev/null || true
  done
}
trap cleanup EXIT

echo "==> Finding latest $SERIES desktop ISO"
BASE_URL="https://releases.ubuntu.com/$SERIES"
curl -fsSL "$BASE_URL/SHA256SUMS" -o SHA256SUMS
ISO_NAME=$(grep -o "ubuntu-[0-9.]*-desktop-amd64\.iso" SHA256SUMS | head -1)
echo "Using $ISO_NAME"

echo "==> Downloading and verifying"
curl -fL --retry 3 -o original.iso "$BASE_URL/$ISO_NAME"
grep "$ISO_NAME" SHA256SUMS | sed "s/$ISO_NAME/original.iso/" | sha256sum -c -

echo "==> Extracting filesystem"
xorriso -osirrox on -indev original.iso \
  -extract /casper/filesystem.squashfs filesystem.squashfs \
  -extract /md5sum.txt md5sum.txt
sudo unsquashfs -d chroot filesystem.squashfs
rm filesystem.squashfs

echo "==> Customizing inside chroot"
sudo mv chroot/etc/resolv.conf chroot/etc/resolv.conf.orig
sudo cp -L /etc/resolv.conf chroot/etc/resolv.conf
sudo mount --bind /dev chroot/dev
sudo mount --bind /dev/pts chroot/dev/pts
sudo mount -t proc proc chroot/proc
sudo mount -t sysfs sys chroot/sys
sudo mount -t tmpfs tmpfs chroot/run

sudo cp "$ROOT/packages.txt" "$ROOT/remove.txt" "$ROOT/customize.sh" chroot/tmp/
sudo tee chroot/tmp/run.sh >/dev/null <<'INNER'
#!/bin/bash
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive HOME=/root LC_ALL=C
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d
printf '%s\n' \
  'deb http://archive.ubuntu.com/ubuntu jammy main restricted universe multiverse' \
  'deb http://archive.ubuntu.com/ubuntu jammy-updates main restricted universe multiverse' \
  'deb http://security.ubuntu.com/ubuntu jammy-security main restricted universe multiverse' \
  > /etc/apt/sources.list
apt-get update
sed -e 's/#.*//' /tmp/packages.txt | xargs -r apt-get install -y
sed -e 's/#.*//' /tmp/remove.txt | xargs -r apt-get purge -y
apt-get autoremove -y --purge
bash /tmp/customize.sh
apt-get clean
rm -rf /var/lib/apt/lists/* /root/.bash_history /usr/sbin/policy-rc.d
INNER
sudo chmod +x chroot/tmp/run.sh
sudo chroot chroot /tmp/run.sh

sudo chroot chroot dpkg-query -W --showformat='${Package} ${Version}\n' | sudo tee filesystem.manifest >/dev/null
sudo rm -rf chroot/tmp/*
cleanup
sudo rm -f chroot/etc/resolv.conf
sudo mv chroot/etc/resolv.conf.orig chroot/etc/resolv.conf
sudo du -sx --block-size=1 chroot | cut -f1 | tr -d '\n' > filesystem.size

echo "==> Compressing new filesystem (this takes a while)"
sudo mksquashfs chroot new.squashfs -comp xz -noappend
sudo rm -rf chroot

echo "==> Updating checksums"
sed -i -E '/casper\/filesystem\.(squashfs|manifest|size)$/d' md5sum.txt
{
  echo "$(md5sum new.squashfs | cut -d' ' -f1)  ./casper/filesystem.squashfs"
  echo "$(md5sum filesystem.manifest | cut -d' ' -f1)  ./casper/filesystem.manifest"
  echo "$(md5sum filesystem.size | cut -d' ' -f1)  ./casper/filesystem.size"
} >> md5sum.txt

echo "==> Repacking ISO (keeps original BIOS + UEFI boot setup)"
xorriso -indev original.iso -outdev "$OUT/$REMIX_NAME.iso" \
  -volid "$REMIX_NAME" \
  -boot_image any replay \
  -map new.squashfs /casper/filesystem.squashfs \
  -map filesystem.manifest /casper/filesystem.manifest \
  -map filesystem.size /casper/filesystem.size \
  -map md5sum.txt /md5sum.txt \
  -commit

ls -lh "$OUT"
