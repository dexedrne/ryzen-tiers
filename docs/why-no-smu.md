# Why this project does not use ryzenadj

The obvious way to cap an AMD laptop's power is `ryzenadj` (or `ryzen_smu`, a Curve Optimizer undervolt, or
`/dev/mem` pokes): they write directly to the CPU's System Management Unit mailbox. That gives you STAPM, slow/fast
PPT and a temperature limit (`--tctl-temp`) in watts and degrees.

On the machine this was built on (an AMD mobile laptop) those writes **froze the whole system, twice
in 24 hours**, with no log line afterwards. The SMU mailbox is an undocumented firmware interface; the embedded
controller, amd-pmf and the platform firmware all talk to it too, and an unsynchronized write from userspace can
race them. The failure mode (a hard freeze) is bad enough that the rule became absolute:

> **Nothing in this project writes the SMU.** No `ryzenadj`, no `ryzen_smu`, no Curve Optimizer, no `/dev/mem`.

What is used instead, all of it standard kernel interface:

| lever | file | effect |
|---|---|---|
| clock ceiling | `cpufreq/scaling_max_freq` | the most direct heat cut: caps the clocks the governor may pick |
| energy preference | `cpufreq/energy_performance_preference` (amd-pstate-epp) | how eagerly the CPU chases performance |
| platform profile | `/sys/firmware/acpi/platform_profile` | the firmware's own sanctioned power-limit set (CPU and iGPU together) |
| CPU boost | `cpufreq/boost` | on/off for clocks above base |

Clock ceilings and EPP do not limit the iGPU; the platform profile does. That is why the guard escalates to the
`low-power` profile at its second step.

If you want real watt caps on a machine where ryzenadj is known-good, nothing here stops you; just do not put it
inside `tier-apply`.

The one thing ryzenadj gave was a *throttle temperature*. Here that job belongs to `thermal-guard` (boost off,
then low-power, then pausing heavy background work), which reacts in seconds and works through the standard
interfaces above.
