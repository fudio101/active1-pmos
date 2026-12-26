# Kernel patches that are not merged yet

Kept here so they are not lost. `dev.sh build` does not apply them: Nura's 7.2.15 kernel already has
everything the phone needs, except the option in [`../touch.config`](../touch.config) and the patches in [`../fixes/`](../fixes).

[`../fixes/`](../fixes) and [`../build-fixes/`](../build-fixes) are different: with `TOUCH=1` those patches are applied.
`fixes/` holds changes from the kernel lists that the phone needs now: `spmi-pmic-arb-clear-stale-irqs.patch` (v2, in review on
2026-12-26) stops the `bad_chained_irq` errors at boot. Those in `build-fixes/` are commits from
mainline Linux that this kernel version needs to build with today's Alpine packages. Drop each one when a new kernel version has it.

| Folder | What | State |
|---|---|---|
| `smb1351-v4/` | Driver for the second charger, as sent to linux-pm on 2026-12-26. sdm660-mainline 7.2 has v2 of it | In review |
| `smb1351-v4-backports-7.2/` | What v4 needs on sdm660-mainline 7.2 (init callback, `devm_kzalloc_obj()`), and the driver change itself on top of v2 | For testing only |
| `vsmart-vendor-prefix/` | `vsmart` in the DT vendor list | Not sent: it needs a mainline device tree that uses it |
| `venus-h264-encode/` | Makes hardware H.264 encoding start on Venus 3xx | Experiment, encoding is not usable yet |

A new version of a series replaces the old folder here once it has been **sent**. Until then it is a draft and
stays in `private/upstream/`.

Kernel work goes to [sdm660-mainline](https://github.com/sdm660-mainline/linux) and the kernel mailing lists.
Follow the current AI rules of the tree you send to, and only a person adds `Signed-off-by`.
