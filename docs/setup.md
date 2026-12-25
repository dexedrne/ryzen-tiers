# Setup

The [README](../README.md) shows how to install and check it.

## What gets installed

| piece | what it does |
|---|---|
| `tier-apply` (root, tiny) | profile x thermal tier -> `scaling_max_freq` + EPP on every CPU |
| `thermal-guard` (user service) | reads Tctl, publishes `cool/warm/hot`, and escalates: boost off, low-power, pause heavy jobs |
| `powerctl` (root, tiny) | the single writer of the power profile: intent file, battery/travel saver, boost hold, AC plug/unplug edges |
| `gamemode/` | Feral gamemode hooks: performance profile + boost + effects off during a game, restored afterwards |
| `waybar/` | two status/click chips: power profile, CPU boost |
| `systemd/`, `udev/` | path units that re-apply the tier the moment profile or tier changes, 5-minute timers, AC edge rule |

The two root scripts go to `/usr/local/bin`, the units to `/etc/systemd/system`, the AC rule to `/etc/udev/rules.d`, and a sudoers file allows **exactly** `powerctl` without a password. It is checked with `visudo -cf` before it is installed. The user parts go to `~/.local/bin`, `~/.config/systemd/user` and `~/.config/ryzen-tiers`.

`./install.sh --uninstall` removes all of it except the battery limit unit. CPU limits reset at reboot; the command to reset them immediately is printed.

## Check it

```sh
cat /run/user/$UID/cpu-tier                 # cool | warm | hot
journalctl -u tier-apply -n 3 --no-pager     # "... clock ceiling 4200 MHz on 16 cpus, EPP balance_power on 16 (no SMU writes)"
sudo powerctl boost status                   # "auto 1"
tail ~/.local/state/ryzen-tiers/guard.log
```

## Your own clock limits

Set them in `/etc/ryzen-tiers.conf`, for example `T_balanced_warm="4000000 balance_power"`. The first number is kHz. It is never set higher than your CPU can go. Valid EPP names are in `/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_available_preferences`. The default table is in [design.md](design.md).

## The guard

The hold times and the extra processes to pause are environment variables, listed at the top of `bin/thermal-guard`. Set them with `systemctl --user edit thermal-guard`:

```ini
[Service]
Environment=GUARD_T1_HOLD=30
Environment="GUARD_HEAVY_EXTRA=x264 HandBrakeCLI"
```

Then `systemctl --user restart thermal-guard`. The temperatures are fixed in the script.

## Battery charge limit

```sh
./install.sh --with-battery-limit
```

This also installs a unit that stops charging at 82 % and starts again at 77 %. Edit `systemd/system/battery-charge-limit.service` first: the battery name and the numbers depend on your laptop, and not every laptop has this setting.

## gamemode

Merge [`gamemode/gamemode.ini.example`](../gamemode/gamemode.ini.example) into `~/.config/gamemode.ini` and write out the path of your home folder in it.

## Safety notes

- The root surface is two short bash scripts that validate their arguments. Read them before installing; `powerctl` is the only helper granted passwordless sudo.
- The guard sends `SIGSTOP` to a short named list of heavy background processes at the emergency step and `SIGCONT` on recovery. It never touches your desktop, browser, terminal or games.
- Everything stateful lives in `/run`, so a reboot always returns to `balanced`, boost auto and travel off.
- It will not save a machine from a blocked intake or a closed lid in a bag. See the known limits in [design.md](design.md).
- Do not test it by running a stress load on your daily laptop. `tests/guard-test.sh` simulates the sensor.

## Tests

```sh
tests/guard-test.sh        # ~30 s, no root: fake sensor + fake powerctl; asserts the timer fix and the recovery path
tests/helper-test.sh       # fake sysfs: tier table, clamping, bad input
scripts/check-no-secrets.sh
```
