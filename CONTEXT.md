# Vsmart Active 1 port

Bringing the Vsmart Active 1 (vsmart-zangyapro, SDM660) up on mainline Linux, on top of Nura
(formerly postmarketOS). This repo is the home of that work.

## Language

**Port**:
Support for the Vsmart Active 1 in mainline Linux, maintained in this repo. Kernel work is also sent
upstream where possible, but a change does not have to be upstream to be part of the Port. It is
judged by which Hardware blocks work, not by any application running on it.
_Avoid_: ROM, build

**Base distro**:
Nura/Alpine as the Port uses it: a source of packages and build tools. Nothing is contributed back
to it.
_Avoid_: upstream (for Nura)

**Target role**:
What the device is meant to be used for: a home server, with or without a display. It decides which
Hardware blocks are worth doing.
_Avoid_: server (unqualified)

**Server profile**:
The local package that turns a fresh install of the Port into the Target role, whatever the Display
mode (battery care, boot-slot copy). It holds only policy. Hardware fixes belong to the Port instead.
_Avoid_: tweaks, hacks, config script

**Display mode**:
What the panel is for on a given install: Headless, Kiosk or Panel, only one at a time. Switching mode does not
need a reflash.
_Avoid_: UI, desktop

**Headless**:
The Display mode where the panel stays dark and offers no login.

**Kiosk**:
The Display mode where the panel shows one full-screen web page that people can touch. Planned: the
repo leaves room for it, but does not provide it yet.

**Panel**:
The Display mode where the panel shows pictures that a computer serves, view only, and is dark
whenever that computer does not answer (`docs/panel.md`).

**Stopgap**:
A Hardware fix carried in the Server profile only until the upstream fix ships in a packaged
kernel or device package. The one exception to "the Server profile holds only policy". Every
Stopgap names its tracking issue and is removed once the packaged fix lands.
_Avoid_: workaround, hack, profile fix

**Hardware block**:
One physical function of the phone that the kernel drives. Each one matches one `status_*` row in
the wiki device feature table (touch, audio, calls, accelerometer…). "More features" means more
Hardware blocks marked working.
_Avoid_: feature (on its own), capability

**Test workload**:
Software run on the device only to exercise the Port. Nobody depends on it, so its downtime costs
nothing. Apps that people do use are not Test workloads.
_Avoid_: production

**Efficiency**:
The main meaning of "performance" for the Port: the device stays cool and stable when idle. It is
judged by idle temperature and the absence of hangs, not by benchmark numbers.
_Avoid_: performance (unqualified)

**Headroom**:
The secondary meaning of "performance": spare CPU and memory for heavier workloads later.
_Avoid_: performance (unqualified), speed
