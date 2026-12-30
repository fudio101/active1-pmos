# active1-pmos

Everything for the Vsmart Active 1 (`vsmart-zangyapro`, Snapdragon 660) on mainline Linux with Nura (formerly postmarketOS): own
packages, touch kernel, build and phone tools, docs, skills. Terms: `CONTEXT.md`. Reasons: `docs/adr/`.

- **`./dev.sh` is the way in** (`./dev.sh help`): it takes the lock, checks, and works the same on macOS, WSL2 and Linux. The skills in
  `.claude/skills/` say how to use it. Settings: `~/.config/active1/config`.
- **One phone, several people.** Changing it needs the user's OK and the lock. Rescue needs a person with a cable.
- **This repo is public.** Names, hosts, addresses, domains, passwords and anybody's own services go into `private/` or `CLAUDE.local.md`
  (both ignored). Before committing, read the diff for them.
- **`private/` exists only on this computer** (backups, stock partition dump, rescue files, drafts). Remove files there by name, only when the user asks.
- **History stays.** Nura's firmware package downloads `vendor-blobs/board-2.bin` from an old commit of this repo: never rewrite history,
  rename the repo or make it private.
- **Nothing goes to Nura/postmarketOS** (merge requests, wiki, bug reports): they ban AI-assisted work. Kernel patches go to sdm660-mainline and the
  kernel lists; only a person adds `Signed-off-by`.
- Work in a branch, open a PR. Tasks are GitHub Issues (`docs/agents/issue-tracker.md`).
- Learned something the hard way? Put it into the skill or doc that would have saved you, in the same PR.
- Shell scripts that run on the phone are POSIX `sh` (BusyBox); `lib/*.sh` must also run on macOS bash 3.2, except `lib/build.sh`.
