#!/bin/sh
# Run as root: sudo ./install.sh   (uninstall: sudo ./install.sh -u)
set -e
cd "$(dirname "$0")"
SBIN=/usr/local/sbin
ACTIONS=/etc/dnf/libdnf5-plugins/actions.d/battery-guard.actions
RULES=/etc/polkit-1/rules.d/10-dnf-battery-guard.rules
DROPIN_DIR=/etc/systemd/system/packagekit-offline-update.service.d
DROPIN=$DROPIN_DIR/battery-guard.conf

if [ "$1" = -u ]; then
    # Remove hooks before the scripts they call.
    rm -f "$ACTIONS" "$RULES" "$DROPIN"
    rmdir "$DROPIN_DIR" 2>/dev/null || true
    rm -f "$SBIN/dnf-battery-guard" "$SBIN/dnf-battery-guard-offline"
    systemctl daemon-reload
    echo "removed"; exit 0
fi

rpm -q libdnf5-plugin-actions >/dev/null || dnf -y install libdnf5-plugin-actions
# Install scripts before the hooks that call them.
install -m 755 dnf-battery-guard "$SBIN/dnf-battery-guard"
install -m 755 dnf-battery-guard-offline "$SBIN/dnf-battery-guard-offline"
install -m 644 battery-guard.actions "$ACTIONS"
install -m 644 10-dnf-battery-guard.rules "$RULES"
install -d -m 755 "$DROPIN_DIR"
install -m 644 packagekit-offline-battery-guard.conf "$DROPIN"
systemctl daemon-reload
echo "installed"
