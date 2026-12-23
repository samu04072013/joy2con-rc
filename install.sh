#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Installs joy2con for the current user from this checkout, without root:
#   ~/.local/share/joy2con/venv          Python environment (sees system packages,
#                                         so the app uses the system's PySide6 and KDE modules)
#   ~/.local/bin/joy2con                 the command
#   ~/.config/systemd/user/joy2con.service   the driver's user service (systemd)
#     or ~/.config/rc/init.d/joy2con         the driver's user service (OpenRC)
#   ~/.local/share/applications/joy2con.desktop and the icon
#
#   ./install.sh               install or update
#   ./install.sh --uninstall   remove all of the above (keeps ~/.config/joy2con)
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
config=${XDG_CONFIG_HOME:-$HOME/.config}
prefix=$data/joy2con
bin=$HOME/.local/bin
unit=$config/systemd/user/joy2con.service
openrc_init=$config/rc/init.d/joy2con
desktop=$data/applications/joy2con.desktop
icon=$data/icons/hicolor/scalable/apps/joy2con.svg

say() { printf '\033[1m%s\033[0m\n' "$*"; }
warn() { printf '\033[33mwarning:\033[0m %s\n' "$*"; }

# Which service manager runs the driver: systemd or OpenRC (user services).
init=none
if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null; then
    init=systemd
elif command -v rc-service >/dev/null && command -v rc-update >/dev/null; then
    init=openrc
fi

if [[ ${1:-} == --uninstall ]]; then
    if command -v systemctl >/dev/null; then
        systemctl --user disable --now joy2con.service 2>/dev/null || true
        systemctl --user daemon-reload 2>/dev/null || true
    fi
    if command -v rc-service >/dev/null; then
        rc-service --user joy2con stop 2>/dev/null || true
        rc-update --user --all delete joy2con 2>/dev/null || true
    fi
    rm -rf "$prefix" "$bin/joy2con" "$unit" "$openrc_init" "$desktop" "$icon"
    say "joy2con removed. Your settings in $config/joy2con were kept."
    exit 0
fi

python3 - <<'EOF' || { echo "joy2con needs Python 3.11 or newer." >&2; exit 1; }
import sys
sys.exit(0 if sys.version_info >= (3, 11) else 1)
EOF

say "Installing joy2con into $prefix"
python3 -m venv --system-site-packages --clear "$prefix/venv"
"$prefix/venv/bin/python" -m pip install --quiet --disable-pip-version-check "$src"
mkdir -p "$bin"
ln -sf "$prefix/venv/bin/joy2con" "$bin/joy2con"

if [[ $init == openrc ]]; then
    mkdir -p "$(dirname "$openrc_init")"
    sed "s|^command=/usr/bin/joy2con$|command=$prefix/venv/bin/joy2con|" \
        "$src/data/joy2con.openrc" > "$openrc_init"
    chmod 755 "$openrc_init"
else
    mkdir -p "$(dirname "$unit")"
    cat > "$unit" <<EOF
[Unit]
Description=joy2con: Switch 2 Joy-Con driver
Documentation=https://github.com/jacc/joy2con
After=bluetooth.target

[Service]
ExecStart=$prefix/venv/bin/joy2con daemon
Restart=on-failure
RestartSec=2

[Install]
WantedBy=default.target
EOF
    systemctl --user daemon-reload 2>/dev/null || true
fi

mkdir -p "$(dirname "$desktop")" "$(dirname "$icon")"
sed "s|^Exec=joy2con|Exec=$prefix/venv/bin/joy2con|" "$src/data/joy2con.desktop" > "$desktop"
install -m644 "$src/joy2con/data/joy2con.svg" "$icon"

# Checks for things this script can't do itself.
if ! "$prefix/venv/bin/python" -c "import PySide6" 2>/dev/null; then
    warn "PySide6 isn't installed, so the app won't start (the driver works without it)."
    echo "  Install your distribution's PySide6 package, plus Kirigami, Kirigami Addons and qqc2-desktop-style."
fi
if [[ ! -w /dev/uhid ]]; then
    warn "you can't write to /dev/uhid yet, which joy2con needs to create controllers. Run once:"
    echo "  sudo install -Dm644 $src/data/70-joy2con.rules /etc/udev/rules.d/70-joy2con.rules"
    echo "  sudo udevadm control --reload && sudo udevadm trigger /dev/uhid"
fi
case ":$PATH:" in *":$bin:"*) ;; *) warn "$bin isn't on your PATH; add it to run 'joy2con' by name." ;; esac

say "Done. Next:"
echo "  joy2con setup                           # one-time Bluetooth settings (asks for your password)"
case $init in
systemd)
    echo "  systemctl --user enable --now joy2con   # start the driver now and at every login"
    ;;
openrc)
    echo "  rc-update --user add joy2con default    # start the driver at every login"
    echo "  rc-service --user joy2con start        # start it now"
    ;;
*)
    echo "  joy2con daemon                          # start the driver (no service manager found)"
    ;;
esac
echo "  joy2con                                 # open the app"
