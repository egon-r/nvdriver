#!/bin/sh
# Removes everything install_nvidia_rs_boot.sh created. Default entries were never modified.
set -eu
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
KVER="${1:-$(uname -r)}"
rm -rf "/lib/modules/$KVER/updates/nvdriver"
depmod -a "$KVER"
systemctl disable --now nvidia-rs-boot.service 2>/dev/null || true
rm -f /etc/systemd/system/nvidia-rs-boot.service
rm -f /boot/loader/entries/*-nvidia-rs.conf
if [ -f /boot/limine.conf ]; then
    awk '/^# nvdriver-rs-begin$/{skip=1} !skip{print} /^# nvdriver-rs-end$/{skip=0}' \
        /boot/limine.conf > /boot/limine.conf.tmp
    mv /boot/limine.conf.tmp /boot/limine.conf
fi
echo "removed."
