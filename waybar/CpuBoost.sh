#!/usr/bin/env bash
# Waybar CPU-boost toggle.
# No arg / "status": JSON for waybar (read-only, no sudo). Click actions call the
# root helper /usr/local/bin/powerctl via NOPASSWD sudo — same pattern as
# PowerProfile.sh, and deliberately reusing powerctl's
# existing sudoers grant rather than adding a second privileged binary.
#
# WHY THIS ISN'T A PLAIN sysfs WRITE:
# boost is already driven by powerctl's battery saver (unplug => boost off,
# replug => boost on, low-power pick => boost off). A standalone toggle would be
# silently reverted by the next power event. So a click here records a MANUAL
# hold in /run/cpu-boost.intent and the saver stops touching boost until the hold
# is released with RMB. The intent lives in /run so it defaults back to auto on
# reboot — a hold can never outlive the session that set it.
BOOST=/sys/devices/system/cpu/cpufreq/boost
INTENT=/run/cpu-boost.intent
DRIVER=/sys/devices/system/cpu/cpufreq/policy0/scaling_driver

act() { # $1 = on|off|toggle|auto
  local err
  if [[ ! -x /usr/local/bin/powerctl ]]; then
    notify-send -u critical "CPU boost" \
      "powerctl not installed — run ./install.sh from the ryzen-tiers repo"
    return 1
  fi
  if err=$(sudo -n /usr/local/bin/powerctl boost "$1" 2>&1); then
    pkill -RTMIN+12 waybar 2>/dev/null || true
  else
    # An older powerctl predates the boost subcommand and exits on its usage
    # line; say so plainly instead of failing silently on click.
    notify-send -u critical "CPU boost" \
      "Failed to set boost $1: ${err:-unknown error}"
    return 1
  fi
}

case "${1:-status}" in
  on|off|auto|toggle) act "$1" ;;
  *)
    raw=$(cat "$BOOST" 2>/dev/null || echo '?')
    intent=$(cat "$INTENT" 2>/dev/null || true)
    case "$intent" in on|off) held=yes ;; *) held=no; intent=auto ;; esac
    drv=$(cat "$DRIVER" 2>/dev/null || echo '?')

    case "$raw" in
      1) icon="󰓅"; label="Boost"; state="ON";  cls="on" ;;
      0) icon="󰾆"; label="Boost"; state="OFF"; cls="off" ;;
      *) icon="󰈜"; label="Boost"; state="$raw"; cls="off" ;;
    esac

    # waybar takes a STRING or an ARRAY for "class". A space-separated string is
    # treated as one literal class name and matches no CSS rule, so multiples
    # must be emitted as a JSON array. (Same trap as PowerProfile.sh.)
    if [[ "$held" == yes ]]; then
      mark=" 󰌾"
      classjson="[\"$cls\",\"manual\"]"
      modetxt="manual hold — saver will not touch it"
      hint='RMB: release back to auto'
    else
      mark=""
      classjson="\"$cls\""
      modetxt="auto — follows the battery saver"
      hint='LMB takes manual control'
    fi

    printf '{"text":"%s %s%s","tooltip":"CPU boost: %s (%s)\\nDriver: %s · %s cores\\nLMB: toggle · RMB: auto · %s","class":%s}\n' \
      "$icon" "$label" "$mark" "$state" "$modetxt" "$drv" "$(nproc)" "$hint" "$classjson"
    ;;
esac
