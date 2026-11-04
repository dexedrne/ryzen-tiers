#!/usr/bin/env bash
# Drives thermal-guard against a fake k10temp and a fake powerctl, with 1-3 s hold times.
# Verifies the timer fix (T1/T2 must actually fire under sustained heat), the recovery path
# (boost released with "auto", previous profile restored) and the published tier.
# No root, no real sysfs, no load: safe to run anywhere. Takes about 30 s.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d); trap 'kill $gpid 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/hwmon0"; echo k10temp > "$T/hwmon0/name"
temp() { echo $(( $1 * 1000 )) > "$T/hwmon0/temp1_input"; }
cat > "$T/powerctl" <<'EOS'
#!/bin/sh
echo "$@" >> "$0.calls"
EOS
chmod +x "$T/powerctl"; printf '#!/bin/sh\n[ "$1" = -n ] && shift\nexec "$@"\n' > "$T/sudo"; chmod +x "$T/sudo"
echo balanced > "$T/intent"
export PATH="$T:$PATH" GUARD_STATE_DIR="$T/state" GUARD_POWERCTL="$T/powerctl" GUARD_TIER_FILE="$T/tier" \
  GUARD_HWMON_GLOB="$T/hwmon*" GUARD_INTENT_FILE="$T/intent" GUARD_AC_FILE="$T/ac" GUARD_TRAVEL_FILE="$T/travel" \
  GUARD_INTERVAL=0.5 GUARD_T1_HOLD=2 GUARD_T2_HOLD=2 GUARD_BACK2_HOLD=3 GUARD_BACK1_HOLD=3 \
  GUARD_TIER_COOL_HOLD=2 GUARD_TIER_HOT_HOLD=2
echo 1 > "$T/ac"
fail=0; ok() { echo "ok   - $1"; }; bad() { echo "FAIL - $1"; fail=1; }
calls() { cat "$T/powerctl.calls" 2>/dev/null; }

temp 60; "$here/bin/thermal-guard" >/dev/null 2>&1 & gpid=$!
sleep 4;  [ "$(cat "$T/tier" 2>/dev/null)" = cool ] && ok "tier cool after sustained low temperature" || bad "tier cool ($(cat "$T/tier" 2>/dev/null))"
temp 88;  sleep 4;  [ "$(cat "$T/tier" 2>/dev/null)" = hot ]  && ok "tier hot after sustained 88 C" || bad "tier hot"
temp 93;  sleep 5;  calls | grep -qx 'boost off' && ok "T1 fired under SUSTAINED heat (timer fix)" || bad "T1 never fired"
temp 97;  sleep 5;  calls | grep -qx 'set low-power' && ok "T2 dropped to low-power" || bad "T2 never fired"
temp 70;  sleep 10
calls | grep -qx 'set balanced' && ok "previous profile (balanced) restored" || bad "profile not restored"
calls | grep -qx 'boost auto'   && ok "boost released to auto (not pinned on)" || bad "boost not released"
calls | grep -qx 'boost on'     && bad "guard pinned boost on" || ok "guard never pins boost on"
[ "$fail" = 0 ] && echo "guard-test: all passed" || { echo "guard-test: FAILED"; echo "--- calls:"; calls; tail -20 "$T/state/guard.log"; exit 1; }
