# Issue tracker: GitHub Issues

Issues and specs live in [GitHub Issues](https://github.com/fudio101/active1-pmos/issues) of
`fudio101/active1-pmos`. Use the `gh` CLI. Check `gh api user --jq .login` first: it must be the
account you mean to write with.

**Everything there is public.** No personal names, emails, host names, addresses, serials, MACs,
home paths or your own services, and no logs that contain them.

## Commands

Add `-R fudio101/active1-pmos` outside this checkout.

```sh
gh issue list --state open --label needs-triage
gh issue view <n> --comments
gh issue create --title "..." --body-file <file> --label needs-triage
gh issue comment <n> --body-file <file>
gh issue edit <n> --add-label ready-for-agent --remove-label needs-triage
gh issue close <n> --comment "..."
```

- Triage state is a label (see `triage-labels.md`). If one is missing, create it once with
  `gh label create <name>`.
- "Publish to the issue tracker" means: create an issue.
- "Fetch the relevant ticket" means: `gh issue view <n> --comments`.

## Wayfinding operations

Used by `/wayfinder`. The **map** is one issue, each ticket is a **child** issue.

- **Map**: an issue labelled `wayfinder:map` with the Notes, Decisions-so-far and Fog sections
  and a task list of its children (`- [ ] #12`).
- **Child ticket**: the question in the body, a `Type:` line
  (`research`/`prototype`/`grilling`/`task`) and `Part of #<map>`.
- **Blocking**: a `Blocked by: #n, #n` line near the top. A ticket is unblocked when all of them
  are closed.
- **Frontier**: open, unblocked and unassigned children; lowest number first.
- **Claim**: assign yourself (`gh issue edit <n> --add-assignee @me`) before any work.
- **Resolve**: comment the answer, close the issue, and add a one-line pointer to the map's
  Decisions-so-far.
