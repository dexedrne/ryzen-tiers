# Design

```
   waybar chip / keybind / gamemode            AC plug (udev)
          |                                          |
          v   sudo -n (one passwordless script)      v
      +-----------+  writes   /run/platform-profile.intent
      | powerctl  |---------> ACPI platform_profile, CPU boost, backlight cap
      +-----------+                |
                                   | PathModified
                                   v
 thermal-guard (user)         +-----------+   cpufreq scaling_max_freq
 reads Tctl every 10 s  ----> | tier-apply|-> energy_performance_preference
 writes cool|warm|hot         +-----------+
   to /run/user/UID/cpu-tier       ^   ^
          |  PathModified          |   | every 5 min (timer) and after resume
          +------------------------+---+
```

## The two inputs of `tier-apply`

*Profile* is what you (or the saver) asked for: `low-power`, `balanced` or `performance`.
*Tier* is how the machine feels right now: `cool`, `warm` or `hot`, decided by `thermal-guard`:

| tier | enter | leave |
|---|---|---|
| cool | 60 s under 68 C | above 72 C |
| hot | 20 s at or over 86 C | below 80 C |
| warm | everything else | |

The table (profile x tier -> kHz ceiling + EPP) is in `bin/tier-apply` and can be overridden cell by cell in
`/etc/ryzen-tiers.conf`.

|  | cool | warm | hot |
|---|---|---|---|
| low-power | 3.2 GHz, power | 3.2 GHz, power | 3.0 GHz, power |
| balanced | 4.6 GHz, balance_performance | 4.2 GHz, balance_power | 3.6 GHz, power |
| performance | 4.8 GHz, performance | 4.4 GHz, balance_performance | 3.8 GHz, balance_power |

Why a tier rather than a temperature-to-frequency curve: the governor already reacts to load in milliseconds. The
tier moves the *ceiling* slowly (tens of seconds, with hysteresis) so it never fights the governor and never flaps.

## `powerctl`: intent, saver, travel mode, boost hold

- **Intent file** `/run/platform-profile.intent` remembers the chosen profile. A 5-minute timer re-asserts it, so
  a stray firmware or udev flip can never silently park the machine on `performance`, while a deliberate pick sticks.
- **Saver**: active when AC is offline *or* travel mode is on. Active means: `low-power` profile, boost off, backlight
  clamped once to 40 % (a one-shot drop, never a re-clamped ceiling, so raising it by hand is not fought).
  Inactive restores `balanced`, boost on and the old brightness.
- **Travel mode** keeps the saver engaged while plugged in, for charging from a weak USB-C brick in a car.
- **Boost hold**: `powerctl boost on|off` records a *manual* hold; the saver then stops touching boost until
  `powerctl boost auto` releases it. All of these live in `/run`, so they reset on reboot and can never strand the
  machine with boost pinned.
- **Edge detection**: `ac-plug` / `ac-unplug` act only on a real online/offline *edge* (state in `/run/ac-online.last`),
  so replayed uevents (PD renegotiation, resume) never clobber a deliberate choice.

## `thermal-guard`

See the header of `bin/thermal-guard`. Its three steps (boost off at 92 C for 60 s, low-power at 96 C for 30 s,
pause heavy background work at 99 C) are deliberately below where the firmware clamps and where it shuts down.

### The timer fix

An earlier version tracked "how long has it been hot" with
`[ "$t" -ge 92 ] && { [ $hot1 -eq 0 ] && hot1=$now; } || hot1=0`.
Once `hot1` is set the inner test is false, the whole `&&` list returns false, and `|| hot1=0` resets the timer on
every pass:

```
now=100 hot1=100
now=110 hot1=0      <- reset, although it is still hot
now=120 hot1=120
now=130 hot1=0
```

so the 60 s and 30 s holds were unreachable and T1/T2 could never fire. The loop now uses `if ... else ... fi`.
`tests/guard-test.sh` drives the guard against a fake sensor and asserts that T1 fires under sustained heat.

### Recovery is deliberately boring

- boost is released with `boost auto`, not pinned `on`: otherwise one heat event would leave boost on even on battery
  until reboot;
- the profile the user had before the guard stepped in is restored, unless the saver is active (battery or travel),
  in which case `low-power` stays.

### Known limits

- It reads Tctl only. Some firmware holds Tctl at 96-98 C, so T3 (99 C) may never trigger. The firmware's shutdown
  sensor is the ACPI thermal zone, not Tctl. Reading both and using the larger is a sensible next step.
- A closed lid in a bag has no airflow; no tier table fixes that. A "lid closed and no external display -> force tier
  hot" clamp would, but it is not implemented.
- Pausing processes (SIGSTOP) only touches a short, named list (ffmpeg, blender, esbuild, vite/tsc builds, headless
  Chromium; add yours with `GUARD_HEAVY_EXTRA`).
