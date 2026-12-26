# SMB1351: an own I2C driver, not the PM660 STAT pin

Without a driver, the board's SMB1351 parallel charger runs on its OTP defaults: its enable pin
is active low, `qcom_smbx` holds the PM660 STAT pin that drives it low, and the float voltage is
4.50 V on a 4.40 V battery. So it charges the battery whenever the PM660 suspends its input
(`charge_behaviour=force-discharge`). We keep it off with a new mainline I2C driver
(`qcom,smb1351`). The driver switches the chip's enable to I2C control and leaves charging
disabled. It sets the float voltage from `monitored-battery`, and it re-applies both on every
VBUS arrival, because the chip is powered only from VBUS and forgets its configuration when VBUS
goes away. Decided on 2026-10-10
([issue #1](https://github.com/fudio101/active1-pmos/issues/1)).

## Considered options
- **Drive STAT high from `qcom_smbx`** (a DT opt-in on `&pm660_charger`): about 10 lines, no
  I2C, and it survives VBUS loss. Rejected for four reasons:
  - It relies on the OTP enable polarity, which stock firmware never relies on, because stock
    always programs the polarity over I2C.
  - It leaves the chip undescribed in DT.
  - It collides with a pending SMB5 rework of `smb_init_seq`.
  - It gives real parallel charging nothing to build on.
- **Own driver** (chosen): the binding describes the chip. The driver learns about VBUS through
  `power-supplies = <&pm660_charger>` and `external_power_changed`. The PM660 plug-in RT status
  (`0x1310` bit 4) stays set while USBIN is suspended, and a device test (2026-10-11) showed
  that the usb-plugin IRQ still fires on unplug and replug in that state, so the driver
  reconfigures the chip about 0.4 s after VBUS settles, even during force-discharge.
- **Both:** rejected. That is two mechanisms for one job.

## Consequences
- **The enable mode is "I2C, 0 = disabled"** (reg `0x06` bits 6:5 = `00`, `0x32` bit 1 = 0),
  not stock's "pin active high". This keeps the chip off whatever the PM660 STAT pin does.
  Verified on the device on 2026-10-10 in force-discharge:
  - Bit 1 = 0: the battery drains at -180 to -330 mA.
  - Bit 1 = 1: fast charge at +250 to +380 mA within 3 s.
  - STAT stayed at `0x42` the whole time.
  Later real parallel charging can toggle the same bit.
- **A reset without a PMIC event** (not observed so far) is caught on the next status read: a
  `status` or `charge_type` read that finds the enable control changed, or gets no answer,
  reports Unknown and queues a reconfigure. A reset chip reads idle while the PM660 charges or
  inhibits, and only charges once the PM660 suspends its input. So the Server profile's
  `charge-limit` drains only while `smb1351-charger` reads exactly "Not charging", which on
  this driver also proves the chip is configured. Anything else falls back to inhibit-charge,
  so a reset during a drain charges for at most one `DRAIN_INTERVAL` (5 s).
- **The `smb1351-setup` Stopgap** in the Server profile stands down while the driver is bound
  (its `--check` then reads the driver's status). It is to be removed once a packaged kernel
  ships the driver. Nura's 7.2.15 kernel does.
