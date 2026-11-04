# Waybar chips

`install.sh` copies the two status/click scripts to `~/.config/ryzen-tiers/waybar/`. Each prints JSON for a
`custom/` module and takes the click actions as arguments.

```jsonc
"custom/powerprofile": {
    "exec": "$HOME/.config/ryzen-tiers/waybar/PowerProfile.sh",
    "return-type": "json", "interval": 5, "signal": 8, "exec-on-event": true,
    "on-click": "$HOME/.config/ryzen-tiers/waybar/PowerProfile.sh cycle",
    "on-click-right": "$HOME/.config/ryzen-tiers/waybar/PowerProfile.sh balanced",
    "on-click-middle": "$HOME/.config/ryzen-tiers/waybar/PowerProfile.sh travel",
    "on-scroll-up": "$HOME/.config/ryzen-tiers/waybar/PowerProfile.sh next",
    "on-scroll-down": "$HOME/.config/ryzen-tiers/waybar/PowerProfile.sh prev",
    "tooltip": true
},
"custom/cpuboost": {
    "exec": "$HOME/.config/ryzen-tiers/waybar/CpuBoost.sh status",
    "return-type": "json", "interval": 5, "signal": 12, "exec-on-event": true,
    "on-click": "$HOME/.config/ryzen-tiers/waybar/CpuBoost.sh toggle",
    "on-click-right": "$HOME/.config/ryzen-tiers/waybar/CpuBoost.sh auto",
    "tooltip": true
}
```

The `signal` numbers are what the scripts and `powerctl` poke after a change (`SIGRTMIN+8` = power chip,
`+12` = boost chip); keep them in sync if you change them.

CSS classes: power chip `low-power`, `balanced`, `performance`, `travel`, `battery`, plus `guarded` /
`emergency` while the thermal guard has stepped in; boost chip `on`, `off`, `manual`. Example colours are in [`waybar/style.css`](../waybar/style.css).

A waybar gotcha worth knowing: `"class"` must be a JSON string or array. A space-separated string is one literal
class name and matches no rule, so the scripts emit arrays when they need several.
