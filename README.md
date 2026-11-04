# ryzen-tiers

**Adaptive power and thermal management for AMD Ryzen laptops, without ever touching the SMU.**

Most "laptop cooling" repos are a fan curve. This is a small control system around one idea: the CPU's **clock ceiling
and energy preference should follow the power profile *and* how hot the machine currently is**, moved slowly and with
hysteresis, using only standard Linux interfaces.

| piece | what it does |
|---|---|
| `tier-apply` (root, tiny) | profile x thermal tier -> `scaling_max_freq` + EPP on every CPU |
| `thermal-guard` (user service) | reads Tctl, publishes `cool/warm/hot`, and escalates: boost off, low-power, pause heavy jobs |
| `powerctl` (root, tiny) | the single writer of the power profile: intent file, battery/travel saver, boost hold, AC plug/unplug edges |
| `gamemode/` | Feral gamemode hooks: performance profile + boost + effects off during a game, restored afterwards |
| `waybar/` | two status/click chips: power profile, CPU boost |
| `systemd/`, `udev/` | path units that re-apply the tier the moment profile or tier changes, 5-minute timers, AC edge rule |

```
                cool (<68 C)               warm                       hot (>=86 C)
low-power     3.2 GHz  power             3.2 GHz  power             3.0 GHz  power
balanced      4.6 GHz  balance_perf      4.2 GHz  balance_power     3.6 GHz  power
performance   4.8 GHz  performance       4.4 GHz  balance_perf      3.8 GHz  balance_power
```
(Defaults for a recent Ryzen mobile laptop; every cell is editable, ceilings are clamped to your CPU's real maximum.)

## Why it avoids ryzenadj

Writing the SMU from userspace (`ryzenadj`, `ryzen_smu`, undervolts, `/dev/mem`) **froze the machine this was built on,
twice in a day**, with nothing in the logs. So the rule is absolute: this project only uses cpufreq, amd-pstate EPP, the
ACPI platform profile and the boost switch. The reasoning and the trade-off (no watt caps) are in
[`docs/why-no-smu.md`](docs/why-no-smu.md).

## Install

Requirements: Linux with `amd-pstate` (EPP mode recommended), systemd, sudo, `jq` and `libnotify` for the bar scripts.

```sh
git clone <this repo> && cd ryzen-tiers
./install.sh --dry-run                 # read what it will do first
./install.sh                           # core
./install.sh --with-battery-limit      # + 77/82 % charge cap (edit the unit first)
```

It installs two root scripts to `/usr/local/bin`, units to `/etc/systemd/system`, an AC rule to
`/etc/udev/rules.d` and a sudoers drop-in that allows **exactly** `powerctl` without a password
(validated with `visudo -cf` before it is installed). Then add the chips from [`docs/waybar.md`](docs/waybar.md) and
merge [`gamemode/gamemode.ini.example`](gamemode/gamemode.ini.example) into your gamemode config.

Check it:

```sh
cat /run/user/$UID/cpu-tier                 # cool | warm | hot
journalctl -u tier-apply -n 3 --no-pager     # "... clock ceiling 4200 MHz on 16 cpus, EPP balance_power on 16 (no SMU writes)"
sudo powerctl boost status                   # "auto 1"
tail ~/.local/state/ryzen-tiers/guard.log
```

### Uninstall

`./install.sh --uninstall` removes everything it installed (scripts, units, udev rule, sudoers, user service). CPU limits
reset at reboot; the command to reset them immediately is printed. The battery-limit unit (if you installed it) is left for you
to remove.

## Tune it

- Table cells: `/etc/ryzen-tiers.conf`, e.g. `T_balanced_warm="4000000 balance_power"`. Valid EPP names are in
  `/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_available_preferences`.
- Guard thresholds and timings: environment variables at the top of `bin/thermal-guard` (`GUARD_T1_HOLD`, ...).
- Extra processes to pause at the emergency step: `GUARD_HEAVY_EXTRA="x264 handbrake-cli"`.

## Safety notes

- The root surface is two short bash scripts that validate their arguments. Read them before installing; powerctl is
  the only helper granted passwordless sudo.
- The guard sends `SIGSTOP` to a short named list of heavy background processes at the emergency step and
  `SIGCONT` on recovery. It never touches your desktop, browser, terminal or games.
- Everything stateful lives in `/run`, so a reboot always returns to `balanced` / boost auto / travel off.
- It will not save a machine from a blocked intake or a closed lid in a bag. See the known limits in [`docs/design.md`](docs/design.md).
- Do not test it by running a stress load on your daily laptop; `tests/guard-test.sh` simulates the sensor.

## Tests

```sh
tests/guard-test.sh        # ~30 s, no root: fake sensor + fake powerctl; asserts the timer fix and the recovery path
tests/helper-test.sh       # fake sysfs: tier table, clamping, bad input
scripts/check-no-secrets.sh
```

## More

- [`docs/design.md`](docs/design.md): data flow, intent/saver/travel semantics, the guard's timer fix, known limits
- [`docs/why-no-smu.md`](docs/why-no-smu.md): the freeze, and what is used instead
- [`docs/waybar.md`](docs/waybar.md): the two chips

Licence: MIT.
