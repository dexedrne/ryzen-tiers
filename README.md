# Ryzen Tiers

Keep an AMD Ryzen laptop cooler. Ryzen Tiers lowers the top clock speed when the CPU gets hot, raises it again when it has cooled down, and follows the power profile you picked. It only uses standard Linux interfaces and never writes to the SMU, so no `ryzenadj` and no undervolting. [Why](docs/why-no-smu.md): that froze the laptop it was made on, twice in a day.

You need `amd-pstate` (best in EPP mode), systemd and sudo. `jq` and `libnotify` are for the bar scripts and the notifications.

```sh
git clone https://github.com/dexedrne/ryzen-tiers.git
cd ryzen-tiers
./install.sh --dry-run    # shows every step, changes nothing
./install.sh
```

Run it as your normal user. It asks for sudo, installs two Bash scripts as root and lets you run one of them, `powerctl`, without a password. Read them first.

From then on:

- `thermal-guard` checks the temperature every 10 seconds. If it stays too high, boost goes off, then the laptop goes to low power, then heavy background jobs are paused until it has cooled down.
- On battery the laptop goes to low power with boost off, and the screen dims once to 40 %. Plugging it in returns to `balanced` and the old brightness.
- Only `powerctl` should set the power profile. If you use TLP, remove it or leave its `PLATFORM_PROFILE` settings empty.

See if it works:

```sh
cat /run/user/$UID/cpu-tier                # cool, warm or hot
journalctl -u tier-apply -n 3 --no-pager   # the clock limit it set
sudo powerctl boost status                 # auto 1
```

`./install.sh --uninstall` removes it. The clock limits reset at the next reboot.

It can't save a laptop with a blocked fan or a closed lid in a bag. Don't try it out with a stress test on a laptop you need: `tests/guard-test.sh` does that with a made-up sensor.

- [docs/setup.md](docs/setup.md): what gets installed, your own clock limits, battery charge limit, gamemode
- [docs/waybar.md](docs/waybar.md): two Waybar chips for power profile and boost, also used by [lilac-rice](https://github.com/dexedrne/lilac-rice)
- [docs/design.md](docs/design.md): how it decides, the full table, known limits

If only new builds should wait until the CPU is cool, [heatguard](https://github.com/dexedrne/heatguard) does that without root, on Intel too.

Tests: `tests/guard-test.sh` and `tests/helper-test.sh`, no root needed. MIT, see [LICENSE](LICENSE).
