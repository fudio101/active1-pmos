# tools

Small readers for upstream sources. They need Node 20 or newer and no packages.
`--help` lists all options and exit codes.

## pmos-wiki.mjs

Reads pages of the Nura (formerly postmarketOS) wiki, as wikitext or with `--html`.
`--url` reads any other page behind the same Anubis proof-of-work protection.
It sends an honest User-Agent, so a site can refuse it.

    node tools/pmos-wiki.mjs "Vsmart Active 1 (vsmart-zangyapro)"

## lore.mjs

Reads the kernel mailing list archive over NNTP: one message, a thread, or the newest
subjects of a list. Port 119 is blocked on some networks. NNTP has no full-text search;
the web search may still answer `pmos-wiki.mjs --url 'https://lore.kernel.org/all/?q=...&x=A'`.

    node tools/lore.mjs list linux-pm -n 10 --grep charger
    node tools/lore.mjs thread '<message-id>' --subjects
    node tools/lore.mjs msg '<message-id>'
