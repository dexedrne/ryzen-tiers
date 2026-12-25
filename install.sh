#!/usr/bin/env bash
# install.sh -- install ryzen-tiers.  Run it as your normal user; it uses sudo only for the root parts.
#
#   ./install.sh                       core: tier-apply, powerctl, units, udev rule, sudoers, guard, bar scripts
#   ./install.sh --with-battery-limit  also install the 77/82 % battery charge cap unit (edit it first!)
#   ./install.sh --dry-run             print what would happen, change nothing
#   ./install.sh --uninstall           remove everything this script installed
#   DESTDIR=/tmp/stage ./install.sh    stage the files into a directory (no sudo, no systemctl); used by the tests
#
# Nothing here writes the SMU. See docs/why-no-smu.md.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

dry=0; uninstall=0; battery=0
for a in "$@"; do
  case "$a" in
    --dry-run) dry=1 ;; --uninstall) uninstall=1 ;; --with-battery-limit) battery=1 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

DEST=${DESTDIR:-}
user=${SUDO_USER:-$(id -un)}
[ "$user" != root ] || { echo "run as your normal user (not root); sudo is called where needed" >&2; exit 1; }
uid=$(id -u "$user")
home=$(getent passwd "$user" | cut -d: -f6)
TIER_FILE="/run/user/$uid/cpu-tier"
BIN=/usr/local/bin; SYS=/etc/systemd/system; UDEV=/etc/udev/rules.d; SUDOERS=/etc/sudoers.d/ryzen-tiers

run() { if [ "$dry" = 1 ]; then echo "+ $*"; elif [ -n "$DEST" ] || [ "$(id -u)" = 0 ]; then "$@"; else sudo "$@"; fi; }
# copy a (possibly templated) file into a root-owned place
put() { # put <mode> <src> <dst> [sed-expr]
  local mode=$1 src=$2 dst=$DEST$3 expr=${4:-}
  run install -d "$(dirname "$dst")"
  if [ -n "$expr" ]; then
    if [ "$dry" = 1 ]; then echo "+ sed '$expr' $src > $dst"; else sed "$expr" "$src" | run tee "$dst" >/dev/null; run chmod "$mode" "$dst"; fi
  else
    run install -m "$mode" "$src" "$dst"
  fi
}
sysctl_() { [ -n "$DEST" ] && return 0; run systemctl "$@"; }
usrctl()  { [ -n "$DEST" ] && return 0; [ "$dry" = 1 ] && { echo "+ systemctl --user $*"; return 0; }; systemctl --user "$@"; }

if [ "$uninstall" = 1 ]; then
  usrctl disable --now thermal-guard.service 2>/dev/null || true
  sysctl_ disable --now tier-apply.timer tier-apply-profile.path tier-apply-tier.path platform-profile-enforce.timer 2>/dev/null || true
  for f in tier-apply.service tier-apply-profile.path tier-apply-tier.path tier-apply.timer \
           platform-profile-enforce.service platform-profile-enforce.timer; do run rm -f "$DEST$SYS/$f"; done
  run rm -f "$DEST$UDEV/99-ac-profile.rules" "$DEST$SUDOERS" "$DEST/etc/ryzen-tiers.conf"
  for f in tier-apply powerctl; do run rm -f "$DEST$BIN/$f"; done
  if [ "$dry" = 1 ]; then echo "+ rm user files: thermal-guard(.service), gamemode-*, ~/.config/ryzen-tiers"; else
    rm -f "$DEST$home/.config/systemd/user/thermal-guard.service" "$DEST$home/.local/bin/thermal-guard" \
          "$DEST$home/.local/bin"/{gamemode-start,gamemode-end,gamemode-toggle}
    rm -rf "$DEST$home/.config/ryzen-tiers"
  fi
  sysctl_ daemon-reload; run udevadm control --reload 2>/dev/null || true
  echo "Removed. CPU limits reset themselves at reboot; to reset now:"
  echo "  for c in /sys/devices/system/cpu/cpu*/cpufreq; do cat \$c/cpuinfo_max_freq | sudo tee \$c/scaling_max_freq; done"
  echo "(kept: the battery-limit unit if you installed it; remove it by hand)"
  exit 0
fi

# ---- preflight (warnings only) ----
drv=$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_driver 2>/dev/null || echo "?")
[ "$drv" = amd-pstate-epp ] || echo "warning: scaling driver is '$drv', not amd-pstate-epp. EPP writes may fail; clock ceilings still apply." >&2
[ -e /sys/firmware/acpi/platform_profile ] || echo "warning: no /sys/firmware/acpi/platform_profile; powerctl needs it." >&2
for dep in jq notify-send; do command -v "$dep" >/dev/null || echo "warning: '$dep' not found (used by the bar scripts / guard notifications)" >&2; done

echo "Installing for user '$user' (uid $uid); guard publishes the tier at $TIER_FILE"
put 755 "$here/bin/tier-apply" "$BIN/tier-apply"
put 755 "$here/bin/powerctl"   "$BIN/powerctl"
put 644 "$here/etc/ryzen-tiers.conf" /etc/ryzen-tiers.conf "s|@TIER_FILE@|$TIER_FILE|"
for u in tier-apply.service tier-apply.timer tier-apply-profile.path platform-profile-enforce.service platform-profile-enforce.timer; do
  put 644 "$here/systemd/system/$u" "$SYS/$u"
done
put 644 "$here/systemd/system/tier-apply-tier.path" "$SYS/tier-apply-tier.path" "s|@TIER_FILE@|$TIER_FILE|"
put 644 "$here/udev/99-ac-profile.rules" "$UDEV/99-ac-profile.rules"

# sudoers: validate BEFORE installing, a broken sudoers file locks you out of sudo
tmp=$(mktemp); sed "s|@USER@|$user|" "$here/etc/sudoers.d-ryzen-tiers.in" > "$tmp"
if command -v visudo >/dev/null; then visudo -cf "$tmp" >/dev/null || { echo "generated sudoers file failed validation, aborting" >&2; rm -f "$tmp"; exit 1; }; fi
put 440 "$tmp" "$SUDOERS"; rm -f "$tmp"

[ "$battery" = 1 ] && put 644 "$here/systemd/system/battery-charge-limit.service" "$SYS/battery-charge-limit.service"

# user side
ub="$DEST$home/.local/bin"; uu="$DEST$home/.config/systemd/user"
if [ "$dry" = 1 ]; then echo "+ install bin/thermal-guard gamemode/* -> $ub ; thermal-guard.service -> $uu"; else
  install -d "$ub" "$uu"
  install -m755 "$here/bin/thermal-guard" "$ub/thermal-guard"
  install -m755 "$here"/gamemode/gamemode-start "$here"/gamemode/gamemode-end "$here"/gamemode/gamemode-toggle "$ub/"
  install -m644 "$here/systemd/user/thermal-guard.service" "$uu/"
  install -d "$DEST$home/.config/ryzen-tiers/waybar"
  install -m755 "$here"/waybar/*.sh "$DEST$home/.config/ryzen-tiers/waybar/"
fi

sysctl_ daemon-reload
run udevadm control --reload 2>/dev/null || true
sysctl_ enable --now tier-apply-profile.path tier-apply-tier.path tier-apply.timer platform-profile-enforce.timer
[ "$battery" = 1 ] && sysctl_ enable --now battery-charge-limit.service
usrctl daemon-reload
usrctl enable --now thermal-guard.service
sysctl_ start tier-apply.service || true

cat <<MSG

Done. Next steps:
  * Waybar modules: docs/waybar.md (scripts are in ~/.config/ryzen-tiers/waybar)
  * gamemode: merge gamemode/gamemode.ini.example into ~/.config/gamemode.ini
  * check:  journalctl -u tier-apply -n 3 --no-pager ; cat $TIER_FILE
  * undo:   ./install.sh --uninstall
MSG
