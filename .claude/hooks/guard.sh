#!/usr/bin/env bash
# PreToolUse hook: stops the few shell commands that cannot be undone here. A seat belt, not a security
# boundary. Exit 2 = blocked, and the message goes back to Claude.
cmd="$(cat)"
block() { echo "Blocked by .claude/hooks/guard.sh: $1" >&2; exit 2; }
has() { printf '%s' "$cmd" | grep -Eq "$1"; }

has 'git( +-[^ ]+( +[^ -][^ ]*)?)* +clean +[^|;&]*-[a-zA-Z]*[xX]' &&
	block "git clean -x deletes ignored files, and private/ holds the only copy of the backups. Delete files by name."
has 'git( +-[^ ]+( +[^ -][^ ]*)?)* +add +([^|;&]* )?(-[a-zA-Z]*f\b|--force)' &&
	block "git add --force would publish ignored files (passwords, backups). Change .gitignore if a file really belongs in the repo."
has 'apk( +-[^ ]+)* +upgrade[^|;&]*( -[a-zA-Z]*a[a-zA-Z]*\b|--available|--prune)' &&
	block "this replaces our kernel and removes our packages on the phone. Use plain: apk upgrade"
{ { has 'git( +-[^ ]+( +[^ -][^ ]*)?)* +push( +[^|;&]*)? (-[a-zA-Z]*f\b|--force)' &&
	{ has 'master' || [ "$(git branch --show-current 2>/dev/null)" = master ]; }; } ||
	has 'push [^|;&]*\+[^ ]*master'; } &&
	block "master's history must stay: Nura's firmware package downloads a file from an old commit."
exit 0
