#!/bin/sh
# Installs nvidia_rs.ko as an OPT-IN boot entry on CachyOS with systemd-boot.
#
# Run as root, against the CURRENTLY RUNNING kernel:
#   1. Copies kernel-open/nvidia_rs*.ko into /lib/modules/$(uname -r)/updates/nvdriver/
#   2. depmod -a
#   3. Installs a systemd oneshot that loads nvidia_rs (+ modeset/drm bridges) ONLY
#      when the kernel cmdline contains nv_rs.boot=1, BEFORE display-manager.
#   4. Clones the newest existing loader entry for the running kernel into
#      <esp>/loader/entries/*-nvidia-rs.conf with an explicit title and
#      module_blacklist=nvidia,nvidia_modeset,nvidia_drm,nvidia_uvm nv_rs.boot=1
#
# Safety: existing entries are not modified. The rust driver loads ONLY from the
# entry you actively pick in the systemd-boot menu (and only after a 10s prompt).
# Uninstall: tools/boot_entry/uninstall_nvidia_rs_boot.sh

set -eu

[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
KVER="$(uname -r)"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="/lib/modules/$KVER/updates/nvdriver"

# --- 1. modules ---
mkdir -p "$OUT"
for m in nvidia_rs nvidia_rs_modeset nvidia_rs_drm nvidia_rs_peermem; do
    [ -f "$ROOT/kernel-open/$m.ko" ] || { echo "missing $ROOT/kernel-open/$m.ko (run 'make modules' first)"; exit 1; }
    install -m 0644 "$ROOT/kernel-open/$m.ko" "$OUT/$m.ko"
done
depmod -a "$KVER"
echo "installed modules to $OUT"

# --- 2. conditional loader service ---
cat > /etc/systemd/system/nvidia-rs-boot.service <<'EOF'
[Unit]
Description=Load nvidia_rs (rust clean-room NVIDIA driver) for this boot
ConditionKernelCommandLine=nv_rs.boot=1
DefaultDependencies=no
After=systemd-modules-load.service
Before=display-manager.service graphical.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/modprobe nvidia_rs
ExecStartPost=/usr/sbin/modprobe nvidia_rs_modeset
ExecStartPost=/usr/sbin/modprobe nvidia_rs_drm
RemainAfterExit=yes

[Install]
WantedBy=graphical.target
EOF
systemctl daemon-reload
systemctl enable nvidia-rs-boot.service >/dev/null 2>&1 || true

# --- 3. clone loader entry for the running kernel ---
ESP=/boot
ENTRIES="$ESP/loader/entries"
[ -d "$ENTRIES" ] || { echo "no $ENTRIES (not systemd-boot?)"; exit 1; }

# newest entry file mentioning the running kernel
src=$(grep -l "linux" "$ENTRIES"/*.conf 2>/dev/null | xargs grep -l "/$KVER" 2>/dev/null | head -1)
[ -n "$src" ] || { echo "no loader entry found for kernel $KVER"; ls "$ENTRIES"; exit 1; }
dst="$ENTRIES/$(basename "$src" .conf)-nvidia-rs.conf"

{
    while IFS= read -r line; do
        case "$line" in
            title=*)  echo "title=CachyOS Linux (nvidia_rs rust driver)";;
            options=*) echo "$line module_blacklist=nvidia,nvidia_modeset,nvidia_drm,nvidia_uvm nv_rs.boot=1";;
            *) echo "$line";;
        esac
    done < "$src"
} > "$dst"

echo "created $dst"
echo ""
echo "OK. Reboot, then in the systemd-boot menu pick 'CachyOS Linux (nvidia_rs rust driver)'."
echo "Default entries are untouched; booting them uses the stock driver."
