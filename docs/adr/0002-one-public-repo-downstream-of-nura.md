# One public repo, downstream of Nura

Everything about the Vsmart Active 1 lives in one public repo, `fudio101/active1-pmos`: kernel
options and pending patches, local packages, build/flash/backup tools, docs and Claude Code skills.
Nura bans AI-assisted contributions and the maintainers work with Claude Code, so we use Nura as
the Base distro and send nothing back. Kernel work still goes to sdm660-mainline and linux-pm.
Decided on 2026-12-26.

## Considered options
- **A new private repo:** rejected. Nura's `firmware-vsmart-zangyapro` downloads `board-2.bin` from a
  commit of `active1-pmos`, so that repo has to stay public anyway and we would keep two.
- **A pmaports fork, or submodules:** rejected. Both are more repos to keep in step.
- **An overlay on a pinned pmaports commit** (chosen): `pmbootstrap` accepts one aports tree, so our
  build script writes our packages and kernel option into a checkout of the pinned commit.

## Consequences
- The repo never goes private, is never renamed, and its history is never rewritten.
- Anything personal (hosts, users, passwords, each person's own services) stays in ignored files.
- When touch is on, the phone runs our kernel build, so we rebuild it for each kernel update.
