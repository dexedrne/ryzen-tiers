#!/usr/bin/env bash
# tier-apply against a fake sysfs: table lookup, kHz clamp, tier fallback, bad input. No root needed.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
for i in 0 1; do d=$T/cpu$i/cpufreq; mkdir -p "$d"; echo 5100000 > "$d/cpuinfo_max_freq"; echo 5100000 > "$d/scaling_max_freq"; echo x > "$d/energy_performance_preference"; done
export RT_TEST=1 RT_CPU_GLOB="$T/cpu[0-9]*/cpufreq" RT_INTENT="$T/intent" RT_PLATFORM="$T/plat" RT_TIER_FILE="$T/tier"
fail=0
check() { # check <label> <expected khz> <expected epp>
  local khz epp; khz=$(cat "$T/cpu0/cpufreq/scaling_max_freq"); epp=$(cat "$T/cpu1/cpufreq/energy_performance_preference")
  if [ "$khz $epp" = "$2 $3" ]; then echo "ok   - $1"; else echo "FAIL - $1: got '$khz $epp', want '$2 $3'"; fail=1; fi
}
echo balanced > "$T/intent"; rm -f "$T/tier";  "$here/bin/tier-apply" >/dev/null; check "balanced, no tier file -> warm" 4200000 balance_power
echo cool > "$T/tier";                         "$here/bin/tier-apply" >/dev/null; check "balanced/cool"  4600000 balance_performance
echo hot  > "$T/tier";                         "$here/bin/tier-apply" >/dev/null; check "balanced/hot"   3600000 power
echo performance > "$T/intent"; echo cool > "$T/tier"; "$here/bin/tier-apply" >/dev/null; check "performance/cool" 4800000 performance
echo low-power > "$T/intent";   echo hot  > "$T/tier"; "$here/bin/tier-apply" >/dev/null; check "low-power/hot"    3000000 power
echo nonsense > "$T/tier";                     "$here/bin/tier-apply" >/dev/null; check "garbage tier -> warm" 3200000 power
echo 3500000 > "$T/cpu0/cpufreq/cpuinfo_max_freq"; echo cool > "$T/tier"; echo performance > "$T/intent"
"$here/bin/tier-apply" >/dev/null; check "ceiling clamped to cpuinfo_max_freq" 3500000 performance
echo balanced > "$T/intent"; "$here/bin/tier-apply" bogus >/dev/null; check "bogus profile -> balanced" 3500000 balance_performance
[ "$fail" = 0 ] && echo "helper-test: all passed" || { echo "helper-test: FAILED"; exit 1; }
