#!/usr/bin/env bash
# Waybar power-profile widget: status, click to cycle, travel/battery saver.
# No arg / "status": JSON for waybar (read-only, no sudo). Click actions call
# the root helper /usr/local/bin/powerctl via NOPASSWD sudo. Chosen profile is enforced by the 5-min watchdog timer.
#
# Automatic saver (powerctl): unplugging AC drops to low-power + CPU boost off
# + backlight to 40%; replugging restores balanced, boost and the old brightness.
# Travel mode (MMB) keeps that saver engaged even while plugged in — for running
# off a weak USB-C PD brick in the car without pegging it at its ceiling.
PP=/sys/firmware/acpi/platform_profile
EPP=/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference
BOOST=/sys/devices/system/cpu/cpufreq/boost
AC=/sys/class/power_supply/AC/online
TRAVEL=/run/power-travel.on
ORDER=(low-power balanced performance)

cur() { cat "$PP" 2>/dev/null || echo unknown; }

have_ctl() {
  if [[ ! -x /usr/local/bin/powerctl ]]; then
    notify-send -u critical "Power profile" \
      "powerctl not installed — run ./install.sh from the ryzen-tiers repo"
    return 1
  fi
}

apply() {
  local err
  have_ctl || return 1
  if err=$(sudo -n /usr/local/bin/powerctl set "$1" 2>&1); then
    pkill -RTMIN+8 waybar
  else
    notify-send -u critical "Power profile" "Failed to set $1: ${err:-unknown error}"
    return 1
  fi
}

travel() { # $1 = on|off|toggle
  local want=$1 err
  have_ctl || return 1
  if [[ "$want" == toggle ]]; then
    [[ -e "$TRAVEL" ]] && want=off || want=on
  fi
  if err=$(sudo -n /usr/local/bin/powerctl travel "$want" 2>&1); then
    if [[ "$want" == on ]]; then
      notify-send -u normal "󰄋 Travel mode ON" \
        "low-power · CPU boost off · screen 40%\nStays saving even while plugged in."
    else
      notify-send -u normal "󰄋 Travel mode OFF" "Back to normal AC behaviour."
    fi
    pkill -RTMIN+8 waybar
  else
    notify-send -u critical "Travel mode" "Failed to set travel $want: ${err:-unknown error}"
    return 1
  fi
}

step() { # $1 = +1 (next) or -1 (prev)
  local c i n=${#ORDER[@]}
  c=$(cur)
  for i in "${!ORDER[@]}"; do [[ "${ORDER[$i]}" == "$c" ]] && break; done
  if [[ "${ORDER[$i]}" != "$c" ]]; then apply balanced; return; fi   # unknown -> safe default
  apply "${ORDER[$(( (i + $1 + n) % n ))]}"
}

case "${1:-status}" in
  cycle|next) step 1 ;;
  prev)       step -1 ;;
  low-power|balanced|performance) apply "$1" ;;
  set)        apply "${2:-balanced}" ;;
  travel)     travel "${2:-toggle}" ;;
  *)
    prof=$(cur)
    epp=$(cat "$EPP" 2>/dev/null || echo '?')
    boost=$(cat "$BOOST" 2>/dev/null || echo '?')
    on_ac=$(cat "$AC" 2>/dev/null || echo 1)
    case "$prof" in
      performance) icon="󰓅"; label="Performance"; warn='\n⚠ HOT profile — click to step back to balanced' ;;
      balanced)    icon="󰾅"; label="Balanced";    warn='' ;;
      low-power)   icon="󰾆"; label="Low-power";   warn='' ;;
      *)           icon="󰈜"; label="$prof";       warn='' ;;
    esac
    # waybar takes a STRING or an ARRAY for "class". A space-separated string is
    # treated as one literal class name and matches no CSS rule, so multiples
    # must be emitted as a JSON array.
    classjson="\"$prof\""
    if [[ -e "$TRAVEL" ]]; then
      icon="󰄋"; label="Travel"; classjson='"travel"'
      warn='\n󰄋 TRAVEL MODE — saving even on AC (MMB to exit)'
    elif [[ "$on_ac" == 0 ]]; then
      classjson="[\"$prof\",\"battery\"]"
    fi
    case "$boost" in 1) boosttxt="on" ;; 0) boosttxt="OFF" ;; *) boosttxt="$boost" ;; esac
    case "$on_ac" in 1) actxt="AC" ;; 0) actxt="battery" ;; *) actxt="?" ;; esac
    # CPU clock ceiling that tier-apply set for the current profile and thermal tier
    mhz=$(( $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq 2>/dev/null || echo 0) / 1000 ))
    tierf="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/cpu-tier"
    tiername=$(head -c 8 "$tierf" 2>/dev/null | tr -dc a-z); tiername=${tiername:-warm}
    ra="tier $tiername"
    [[ "$mhz" -gt 0 ]] && ra="$ra · clocks up to $(awk -v m="$mhz" 'BEGIN{printf "%.1f", m/1000}') GHz"
    guard="not running"; gclass=""
    if read -r gts gtemp g1 g2 g3 < "${XDG_STATE_HOME:-$HOME/.local/state}/ryzen-tiers/guard.now" 2>/dev/null; then
      if (( $(date +%s) - gts < 90 )); then
        case "$g3$g2$g1" in
          t3=1*)            guard="EMERGENCY ${gtemp}: heavy jobs paused"; gclass="emergency" ;;
          *t2=1*)           guard="low-power + boost off (${gtemp})"; gclass="guarded" ;;
          *t1=1)            guard="boost off (${gtemp})"; gclass="guarded" ;;
          *)                guard="ok (${gtemp})" ;;
        esac
      fi
    fi
    if [[ -n "$gclass" ]]; then
      icon="$icon 󰈸"
      if [[ "$classjson" == \[* ]]; then classjson="${classjson%]},\"$gclass\"]"; else classjson="[$classjson,\"$gclass\"]"; fi
    fi
    [[ "$prof" == performance ]] && warn='\nPerformance: highest clock ceiling, runs hot'
    printf '{"text":"%s %s","tooltip":"Power profile: %s · CPU EPP: %s\\nBoost: %s · On: %s\\nCPU tier: %s\\nThermal guard: %s%s\\nLMB: next mode · RMB: balanced · MMB: travel mode · scroll: step","class":%s}\n' \
      "$icon" "$label" "$prof" "$epp" "$boosttxt" "$actxt" "$ra" "$guard" "$warn" "$classjson"
    ;;
esac
