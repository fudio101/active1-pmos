#!/usr/bin/env node
// Read the kernel mailing list archive (lore) over NNTP.
// Run with --help for usage. Needs Node 20 or newer, no packages.

import net from 'node:net';
import { writeFileSync } from 'node:fs';

const SERVER = process.env.LORE_NNTP || 'nntp.lore.kernel.org:119';
const CHUNK = 2000;            // articles per header request
const ROOT_MARGIN = 200;       // patches can be archived shortly before their cover letter

const EXIT = { ok: 0, notFound: 1, usage: 2, network: 3 };

class Failure extends Error {
  constructor(code, message) { super(message); this.code = code; }
}
const usageError = (m) => new Failure(EXIT.usage, m);
const notFound = (m) => new Failure(EXIT.notFound, m);
const networkError = (m) => new Failure(EXIT.network, m);

// ---------- command line ----------
// The parser and --help both read these two tables.
const COMMANDS = {
  msg: { args: '<message-id>', help: 'print one message (all headers and the raw body)' },
  thread: { args: '<message-id>', help: 'print the whole thread of a message, as mbox' },
  list: { args: '<list>', help: 'newest messages of a list: date | sender | subject | id' },
};
const OPTIONS = [
  { flags: ['-n', '--count'], key: 'count', value: 'N', def: 20, for: 'list', help: 'how many messages to show' },
  { flags: ['--grep'], key: 'grep', value: 'TEXT', for: 'list', help: 'only subjects or senders that contain TEXT (any case)' },
  { flags: ['--subjects'], key: 'subjects', for: 'thread', help: 'one line per message instead of the mbox' },
  { flags: ['--list'], key: 'list', value: 'NAME', for: 'thread', help: 'list to search (default: taken from the message)' },
  { flags: ['--max'], key: 'max', value: 'N', def: 200, for: 'thread', help: 'most messages to fetch' },
  { flags: ['--scan'], key: 'scan', value: 'N', def: 20000, for: 'list --grep, thread', help: 'most articles to look through' },
  { flags: ['--out'], key: 'out', value: 'FILE', help: 'write to FILE instead of stdout' },
  { flags: ['--timeout'], key: 'timeout', value: 'SECONDS', def: 30, help: 'give up when the server is silent this long' },
  { flags: ['--quiet'], key: 'quiet', help: 'no progress notes on stderr' },
  { flags: ['-h', '--help'], key: 'help', help: 'show this help' },
];

function helpText() {
  const table = (rows) => {
    const width = Math.max(...rows.map(([left]) => left.length));
    return rows.map(([left, right]) => `  ${left.padEnd(width)}  ${right}`).join('\n');
  };
  return `Read the kernel mailing list archive (lore) over NNTP.

Usage: node lore.mjs <command> <argument> [options]

Commands:
${table(Object.entries(COMMANDS).map(([name, c]) => [`${name} ${c.args}`, c.help]))}

Options:
${table(OPTIONS.map((o) => [
    `${o.flags.join(', ')}${o.value ? ` ${o.value}` : ''}`,
    `${o.for ? `(${o.for}) ` : ''}${o.help}${o.def === undefined ? '' : ` [${o.def}]`}`,
  ]))}

<message-id> is the Message-ID, with or without < >, or a lore.kernel.org link to the message.
<list> is a short name (linux-pm, linux-arm-msm) or a full group name (dev.linux.lists.mfd).

Examples:
  node lore.mjs list linux-pm -n 10 --grep charger
  node lore.mjs thread '<id@example.org>' --subjects

What NNTP cannot do:
  No full-text search, and no search by file name, author or date on the server.
  "list --grep" only matches subjects and senders of the newest --scan articles.
  "thread" reads the headers of one list from the first message of the thread
  forward, up to --scan articles. Replies that only went to another list, or that
  came later than that, are not found. There is no web page or patch state here.
  For full-text search, the web interface may answer (it can refuse at any time):
  node pmos-wiki.mjs --url 'https://lore.kernel.org/all/?q=s:charger&x=A'

Server: ${SERVER} (set LORE_NNTP=host:port to change it). Plain port 119 is blocked
on some networks.

Exit codes: 0 ok, 1 not found, 2 wrong usage, 3 network or server error.`;
}

function parseArgs(argv) {
  const opt = Object.fromEntries(OPTIONS.map((o) => [o.key, o.def]));
  const words = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('-')) { words.push(a); continue; }
    const o = OPTIONS.find((x) => x.flags.includes(a));
    if (!o) throw usageError(`unknown option: ${a}`);
    if (!o.value) { opt[o.key] = true; continue; }
    const v = argv[++i];
    if (v === undefined) throw usageError(`${a} needs a value`);
    if (typeof o.def === 'number') {
      if (!/^\d+$/.test(v) || Number(v) < 1) throw usageError(`${a} needs a whole number above 0`);
      opt[o.key] = Number(v);
    } else opt[o.key] = v;
  }
  if (opt.help) return opt;
  const [command, argument, ...rest] = words;
  if (!command) throw usageError('no command');
  if (!Object.hasOwn(COMMANDS, command)) throw usageError(`unknown command: ${command}`);
  if (!argument || rest.length) throw usageError(`"${command}" takes one argument: ${COMMANDS[command].args}`);
  return { ...opt, command, argument };
}

// Message-ID, <Message-ID> or lore link -> <Message-ID>.
function parseMessageId(arg) {
  let id = arg.trim();
  if (/^https?:\/\//i.test(id)) {
    try { id = decodeURIComponent(new URL(id).pathname.split('/').filter(Boolean)[1] || ''); }
    catch { throw usageError(`cannot read this link: ${arg}`); }
  }
  id = id.replace(/^<|>$/g, '');
  // Printable ASCII only, so that nothing can add a second NNTP command.
  if (!/^[!-;=?-~]{1,248}$/.test(id)) throw usageError(`not a Message-ID: ${arg}`);
  return `<${id}>`;
}

function checkListName(name) {
  if (!/^[A-Za-z0-9_+.-]+$/.test(name)) throw usageError(`not a list name: ${name}`);
  return name;
}

// ---------- NNTP ----------
// Text is kept as latin1 (one character per byte), so message bodies pass through unchanged.
const MULTILINE = new Set([100, 101, 215, 220, 221, 222, 224, 225, 230, 231]);
const utf8 = (s) => Buffer.from(s, 'latin1').toString('utf8');

class Nntp {
  #socket; #buffer = ''; #pos = 0; #error = null; #wake = () => {};

  static async connect(server, timeoutSeconds) {
    const m = server.match(/^(.+):(\d+)$/);
    if (!m || Number(m[2]) < 1 || Number(m[2]) > 65535) throw usageError(`LORE_NNTP must be host:port, got: ${server}`);
    const n = new Nntp();
    const s = net.connect({ host: m[1], port: Number(m[2]) });
    n.#socket = s;
    s.setEncoding('latin1');
    s.setTimeout(timeoutSeconds * 1000);
    s.on('data', (d) => { n.#buffer = n.#buffer.slice(n.#pos) + d; n.#pos = 0; n.#wake(); });
    s.on('timeout', () => s.destroy(new Error(`no answer for ${timeoutSeconds} s`)));
    s.on('error', (e) => { n.#error ??= networkError(`${server}: ${e.message || e.code}`); n.#wake(); });
    s.on('close', () => { n.#error ??= networkError(`${server}: connection closed by the server`); n.#wake(); });
    const greeting = await n.#line();
    if (!/^20[01] /.test(greeting)) {
      s.destroy();
      throw networkError(`${server}: unexpected greeting: ${greeting.slice(0, 120)}`);
    }
    return n;
  }

  async #line() {
    for (;;) {
      const end = this.#buffer.indexOf('\n', this.#pos);
      if (end >= 0) {
        const line = this.#buffer.slice(this.#pos, this.#buffer[end - 1] === '\r' ? end - 1 : end);
        this.#pos = end + 1;
        return line;
      }
      if (this.#error) throw this.#error;
      await new Promise((resolve) => { this.#wake = resolve; });
    }
  }

  async command(text) {
    if (this.#error) throw this.#error;
    this.#socket.write(`${text}\r\n`, 'latin1');
    const status = await this.#line();
    const code = Number(status.slice(0, 3));
    const lines = [];
    if (MULTILINE.has(code)) {
      // A lone "." ends the block. Any other line that starts with "." had one dot added.
      for (let l = await this.#line(); l !== '.'; l = await this.#line()) lines.push(l.startsWith('.') ? l.slice(1) : l);
    }
    return { code, status, lines };
  }

  close() {
    this.#socket.removeAllListeners('close');
    this.#socket.end('QUIT\r\n');
    this.#socket.setTimeout(2000, () => this.#socket.destroy());
  }
}

const unexpected = (what, r) => networkError(`${what}: server said "${r.status.slice(0, 160)}"`);

// One header of every article in lo..hi: Map of article number -> value.
async function header(nntp, name, lo, hi) {
  const r = await nntp.command(`HDR ${name} ${lo}-${hi}`);
  if (r.code === 420 || r.code === 423) return new Map();     // no article in this range
  if (r.code !== 225) throw unexpected(`HDR ${name}`, r);
  return new Map(r.lines.map((l) => {
    const space = l.indexOf(' ');
    return space < 0 ? [Number(l), ''] : [Number(l.slice(0, space)), l.slice(space + 1)];
  }));
}

// Select the group of a list. Returns { group, low, high }.
async function selectList(nntp, name) {
  checkListName(name);
  let group = name.includes('.') ? name : `org.kernel.vger.${name}`;
  let r = await nntp.command(`GROUP ${group}`);
  if (r.code === 411 && !name.includes('.')) {
    // Not a vger list: look for any group whose last part is this name.
    const found = await nntp.command(`LIST ACTIVE *.${name}`);
    if (found.code !== 215) throw unexpected('LIST ACTIVE', found);
    const groups = found.lines.map((l) => l.split(' ')[0]);
    if (groups.length > 1) throw notFound(`"${name}" matches several groups, give one of: ${groups.join(', ')}`);
    if (groups.length === 1) {
      group = groups[0];
      r = await nntp.command(`GROUP ${group}`);
    }
  }
  if (r.code === 411) throw notFound(`no such list: ${name}`);
  if (r.code !== 211) throw unexpected('GROUP', r);
  const [, , low, high] = r.status.split(' ').map(Number);
  return { group, low, high };
}

async function article(nntp, ref) {
  const r = await nntp.command(`ARTICLE ${ref}`);
  if (r.code === 430 || r.code === 423) throw notFound(`no such message: ${ref}`);
  if (r.code !== 220) throw unexpected('ARTICLE', r);
  return r.lines;
}

// Headers of one message, unfolded, names in lower case.
async function headersOf(nntp, id) {
  const r = await nntp.command(`HEAD ${id}`);
  if (r.code === 430) throw notFound(`no such message: ${id}`);
  if (r.code !== 221) throw unexpected('HEAD', r);
  const head = new Map();
  let last;
  for (const line of r.lines) {
    if (/^[ \t]/.test(line) && last) { head.set(last, `${head.get(last)} ${line.trim()}`); continue; }
    const colon = line.indexOf(':');
    if (colon < 0) continue;
    last = line.slice(0, colon).toLowerCase();
    if (head.has(last)) last = undefined;        // keep the first one
    else head.set(last, line.slice(colon + 1).trim());
  }
  return head;
}

const messageIds = (value) => value?.match(/<[^<>\s]+>/g) ?? [];
const row = (date, from, subject, id) => [date, from, subject, id].map((v) => utf8(v ?? '')).join(' | ');

// ---------- commands ----------
async function newest(nntp, opt, note) {
  const { group, low, high } = await selectList(nntp, opt.argument);
  const wanted = opt.grep?.toLowerCase();
  const rows = [];
  let hi = high, scanned = 0;
  while (rows.length < opt.count && hi >= low && !(wanted && scanned >= opt.scan)) {
    const size = wanted ? Math.min(CHUNK, opt.scan - scanned) : Math.min(CHUNK, opt.count - rows.length);
    const lo = Math.max(low, hi - size + 1);
    const subjects = await header(nntp, 'Subject', lo, hi);
    const senders = await header(nntp, 'From', lo, hi);
    const picked = [...subjects.keys()].sort((a, b) => b - a)
      .filter((n) => !wanted || utf8(`${subjects.get(n)}\n${senders.get(n)}`).toLowerCase().includes(wanted))
      .slice(0, opt.count - rows.length);
    if (picked.length) {
      const from = picked.at(-1), to = picked[0];
      const dates = await header(nntp, 'Date', from, to);
      const ids = await header(nntp, 'Message-ID', from, to);
      for (const n of picked) rows.push(row(dates.get(n), senders.get(n), subjects.get(n), ids.get(n)));
    }
    scanned += hi - lo + 1;
    hi = lo - 1;
  }
  if (wanted) note(`${group}: looked at the newest ${scanned} articles, ${rows.length} match`);
  if (!rows.length) throw notFound(wanted ? `nothing matches "${opt.grep}" (see --scan)` : `${group} is empty`);
  return Buffer.from(`${rows.join('\n')}\n`, 'utf8');
}

// Article number of a message in the selected group, or 0 when the group does not have it.
async function numberOf(nntp, id) {
  const r = await nntp.command(`STAT ${id}`);
  if (r.code === 430) return 0;
  if (r.code !== 223) throw unexpected('STAT', r);
  const n = Number(r.status.split(' ')[1]);
  return n && (await header(nntp, 'Message-ID', n, n)).get(n) === id ? n : 0;
}

async function thread(nntp, opt, note) {
  const id = parseMessageId(opt.argument);
  const head = await headersOf(nntp, id);
  const root = messageIds(head.get('references'))[0] ?? messageIds(head.get('in-reply-to'))[0] ?? id;

  let name = opt.list;
  if (!name) {
    // Prefer a subject list: linux-kernel is so busy that --scan covers only a few days of it.
    const groups = (head.get('newsgroups') ?? '').split(',').map((g) => g.trim()).filter(Boolean);
    const narrow = groups.filter((g) => g !== 'org.kernel.vger.linux-kernel' && !g.startsWith('org.kernel.feeds.'));
    name = narrow.find((g) => g.startsWith('org.kernel.vger.')) ?? narrow[0] ?? groups[0];
    if (!name) throw notFound(`cannot tell which list has ${id}, give --list`);
  }
  const { group, low, high } = await selectList(nntp, name);

  let first = await numberOf(nntp, root);
  if (!first) {
    first = await numberOf(nntp, id);
    if (!first) throw notFound(`${group} does not have ${id}, try another --list`);
    if (root !== id) note(`warning: the first message of the thread is not in ${group}`);
  }
  const start = Math.max(low, first - ROOT_MARGIN);
  const end = Math.min(high, first + opt.scan);
  note(`${group}: looking at articles ${start}-${end}`);

  const known = new Set([root, id]);
  const found = [];               // { n, line }
  for (let lo = start; lo <= end; lo += CHUNK) {
    const hi = Math.min(end, lo + CHUNK - 1);
    const ids = await header(nntp, 'Message-ID', lo, hi);
    const refs = await header(nntp, 'References', lo, hi);
    const members = [];
    for (const [n, mid] of ids) {
      if (known.has(mid) || messageIds(refs.get(n)).some((r) => known.has(r))) { known.add(mid); members.push(n); }
    }
    if (opt.subjects && members.length) {
      const from = members[0], to = members.at(-1);
      const dates = await header(nntp, 'Date', from, to);
      const senders = await header(nntp, 'From', from, to);
      const subjects = await header(nntp, 'Subject', from, to);
      for (const n of members) found.push({ n, line: row(dates.get(n), senders.get(n), subjects.get(n), ids.get(n)) });
    } else for (const n of members) found.push({ n });
  }
  if (!found.length) throw notFound(`no message of this thread found in ${group}`);
  if (end < high) note(`warning: stopped at article ${end} of ${high}, later replies are not included (see --scan)`);
  if (found.length > opt.max) note(`warning: ${found.length} messages, only the first ${opt.max} are shown (see --max)`);
  const shown = found.slice(0, opt.max);
  note(`${shown.length} message(s)`);

  if (opt.subjects) return Buffer.from(`${shown.map((f) => f.line).join('\n')}\n`, 'utf8');
  let mbox = '';
  for (const { n } of shown) {
    const lines = (await article(nntp, n)).map((l) => (/^>*From /.test(l) ? `>${l}` : l));
    mbox += `From mboxrd@z Thu Jan  1 00:00:00 1970\n${lines.join('\n')}\n\n`;
  }
  return Buffer.from(mbox, 'latin1');
}

async function message(nntp, opt) {
  const lines = await article(nntp, parseMessageId(opt.argument));
  return Buffer.from(`${lines.join('\n')}\n`, 'latin1');
}

// ---------- main ----------
async function main() {
  const opt = parseArgs(process.argv.slice(2));
  if (opt.help) { console.log(helpText()); return; }
  // Reject bad arguments before connecting.
  if (opt.command === 'list') checkListName(opt.argument);
  else parseMessageId(opt.argument);
  if (opt.list) checkListName(opt.list);

  const note = (m) => { if (!opt.quiet) console.error(m); };
  const nntp = await Nntp.connect(SERVER, opt.timeout);
  try {
    const run = { msg: message, thread, list: newest }[opt.command];
    const out = await run(nntp, opt, note);
    if (opt.out) {
      try { writeFileSync(opt.out, out); } catch (e) { throw usageError(`cannot write ${opt.out}: ${e.message}`); }
      note(`wrote ${opt.out} (${out.length} bytes)`);
    } else process.stdout.write(out);
  } finally {
    nntp.close();
  }
}

// A closed pipe (for example "| head") is not an error.
process.stdout.on('error', (e) => { if (e.code === 'EPIPE') process.exit(EXIT.ok); throw e; });

main().catch((e) => {
  const code = e instanceof Failure ? e.code : EXIT.network;
  console.error(`lore: ${e.message}`);
  if (code === EXIT.usage) console.error('Run "node lore.mjs --help".');
  process.exitCode = code;
});
