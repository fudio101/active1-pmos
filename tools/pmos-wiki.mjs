#!/usr/bin/env node
// Read pages of the Nura (formerly postmarketOS) wiki, or any URL behind the same Anubis
// proof-of-work page. Run with --help for usage. Needs Node 20 or newer, no packages.

import crypto from 'node:crypto';
import { chmodSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

const BASE = (process.env.PMOS_WIKI_BASE || 'https://wiki.nura.eco').replace(/\/+$/, '');
const COOKIE_FILE = process.env.PMOS_WIKI_COOKIE_FILE || join(homedir(), '.pmos-wiki-cookie.json');
const USER_AGENT = 'pmos-wiki (command-line reader)';
// Newer Anubis adds a per-site suffix to the cookie name, so match the prefix.
const AUTH_PREFIX = 'techaro.lol-anubis-auth';
const HTTP_TIMEOUT_MS = 30_000;
const POW_TIMEOUT_MS = 60_000;

const EXIT = { ok: 0, notFound: 1, usage: 2, network: 3, refused: 4 };

class Failure extends Error {
  constructor(code, message) { super(message); this.code = code; }
}
const usageError = (m) => new Failure(EXIT.usage, m);
const notFound = (m) => new Failure(EXIT.notFound, m);
const networkError = (m) => new Failure(EXIT.network, m);
const refused = (m) => new Failure(EXIT.refused, m);

// ---------- command line ----------
// The parser and --help both read this table.
const OPTIONS = [
  { flags: ['--url'], key: 'url', value: 'URL', help: 'fetch this http(s) URL and print the body (can be repeated)' },
  { flags: ['--html'], key: 'html', help: 'wiki pages as rendered HTML instead of wikitext' },
  { flags: ['--out'], key: 'out', value: 'FILE', help: 'write to FILE instead of stdout' },
  { flags: ['--fresh'], key: 'fresh', help: 'ignore the cached cookie' },
  { flags: ['--quiet'], key: 'quiet', help: 'no progress notes on stderr' },
  { flags: ['-h', '--help'], key: 'help', help: 'show this help' },
];

function helpText() {
  const rows = OPTIONS.map((o) => [`${o.flags.join(', ')}${o.value ? ` ${o.value}` : ''}`, o.help]);
  const width = Math.max(...rows.map(([left]) => left.length));
  return `Read pages of the Nura (postmarketOS) wiki.

Usage: node pmos-wiki.mjs [options] "<Page title>" ["<Page 2>" ...]

Options:
${rows.map(([left, right]) => `  ${left.padEnd(width)}  ${right}`).join('\n')}

Examples:
  node pmos-wiki.mjs "Vsmart Active 1 (vsmart-zangyapro)"
  node pmos-wiki.mjs --html --out page.html "Help:Device page"

The wiki is ${BASE} (set PMOS_WIKI_BASE to change it).
If a site answers with an Anubis proof-of-work page, it is solved and the cookie is
kept in ${COOKIE_FILE} (mode 0600, set PMOS_WIKI_COOKIE_FILE to change it).
The tool says who it is ("${USER_AGENT}"); a site may refuse it.
For the kernel mailing lists use lore.mjs.

Exit codes: 0 ok, 1 page not found, 2 wrong usage, 3 network or server error,
4 refused by the Anubis protection.`;
}

function parseArgs(argv) {
  const opt = { jobs: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('-')) { opt.jobs.push({ kind: 'wiki', arg: a }); continue; }
    const o = OPTIONS.find((x) => x.flags.includes(a));
    if (!o) throw usageError(`unknown option: ${a}`);
    if (!o.value) { opt[o.key] = true; continue; }
    const v = argv[++i];
    if (v === undefined) throw usageError(`${a} needs a value`);
    if (o.key === 'url') {
      if (!/^https?:\/\//i.test(v) || !URL.canParse(v)) throw usageError(`--url needs an http(s) URL, got: ${v}`);
      opt.jobs.push({ kind: 'url', arg: v });
    } else opt[o.key] = v;
  }
  if (!opt.help && !opt.jobs.length) throw usageError('nothing to read: give a page title or --url');
  return opt;
}

// ---------- cookies (one jar per host) ----------
let options = {};
const note = (m) => { if (!options.quiet) console.error(m); };
const jars = new Map();
const isAuthName = (n) => n === AUTH_PREFIX || n.startsWith(`${AUTH_PREFIX}-`);
const authName = (jar) => [...jar.keys()].find(isAuthName);

function expiry(token) {
  try { return JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString()).exp || 0; }
  catch { return 0; }
}

function readCache() {
  try {
    const data = JSON.parse(readFileSync(COOKIE_FILE, 'utf8'));
    return data && typeof data === 'object' ? data : {};
  } catch { return {}; }
}

function restrictCache() {
  try { chmodSync(COOKIE_FILE, 0o600); } catch { /* no file yet */ }
}

function jarOf(host) {
  let jar = jars.get(host);
  if (jar) return jar;
  jar = new Map();
  jars.set(host, jar);
  if (options.fresh) return jar;
  restrictCache();
  const entry = readCache()[host];
  const left = entry?.auth ? expiry(entry.auth) * 1000 - Date.now() : 0;
  if (left > 60_000) {
    jar.set(entry.name || AUTH_PREFIX, entry.auth);
    note(`${host}: using the cached cookie (about ${Math.round(left / 3.6e6)} h left)`);
  }
  return jar;
}

function saveCookie(host) {
  const jar = jars.get(host);
  const name = authName(jar);
  const auth = jar.get(name);
  const data = { ...readCache(), [host]: { name, auth, exp: expiry(auth) } };
  try {
    writeFileSync(COOKIE_FILE, JSON.stringify(data, null, 2), { mode: 0o600 });
    restrictCache();               // "mode" only counts when the file is new
    note(`${host}: cookie cached`);
  } catch (e) { note(`could not write the cookie cache: ${e.message}`); }
}

function updateJar(jar, res) {
  for (const cookie of res.headers.getSetCookie()) {
    const pair = cookie.split(';')[0];
    const eq = pair.indexOf('=');
    if (eq < 1) continue;
    const name = pair.slice(0, eq).trim();
    const value = pair.slice(eq + 1).trim();
    if (value) jar.set(name, value); else jar.delete(name);
  }
}

// ---------- HTTP and Anubis ----------
async function request(url, jar) {
  const headers = { 'User-Agent': USER_AGENT };
  if (jar.size) headers.Cookie = [...jar].map(([n, v]) => `${n}=${v}`).join('; ');
  try {
    const res = await fetch(url, { headers, redirect: 'manual', signal: AbortSignal.timeout(HTTP_TIMEOUT_MS) });
    updateJar(jar, res);
    return { res, buf: Buffer.from(await res.arrayBuffer()) };
  } catch (e) {
    throw networkError(`${new URL(url).host}: ${e.cause?.code || e.cause?.message || e.message}`);
  }
}

const sha256hex = crypto.hash
  ? (s) => crypto.hash('sha256', s, 'hex')
  : (s) => crypto.createHash('sha256').update(s).digest('hex');

const scriptJson = (html, id) => {
  const m = html.match(new RegExp(`<script id="${id}"[^>]*>([\\s\\S]*?)</script>`));
  if (!m) return null;
  try { return JSON.parse(m[1]); } catch { return null; }
};

// Solve the challenge found in `html` (the answer to GET `url`) and get the auth cookie.
async function solveChallenge(url, html, jar) {
  const host = new URL(url).host;
  const data = scriptJson(html, 'anubis_challenge');
  if (!data?.challenge?.randomData) throw refused(`${host}: Anubis sent a page without a usable challenge`);
  const algorithm = data.rules?.algorithm || data.challenge.method || 'fast';
  if (algorithm !== 'fast' && algorithm !== 'slow') {
    throw refused(`${host}: Anubis asks for the "${algorithm}" challenge, which this tool cannot solve`);
  }
  const { randomData, id } = data.challenge;
  const difficulty = data.challenge.difficulty ?? data.rules?.difficulty;
  if (!Number.isInteger(difficulty) || difficulty < 0) throw refused(`${host}: unknown challenge difficulty`);

  const prefix = '0'.repeat(difficulty);
  const t0 = Date.now();
  let nonce = 0, hash = sha256hex(randomData + nonce);
  while (!hash.startsWith(prefix)) {
    hash = sha256hex(randomData + ++nonce);
    if (nonce % 100_000 === 0 && Date.now() - t0 > POW_TIMEOUT_MS) {
      throw refused(`${host}: difficulty ${difficulty} not solved in ${POW_TIMEOUT_MS / 1000} s`);
    }
  }
  const elapsed = Date.now() - t0;
  note(`${host}: solved proof of work, difficulty ${difficulty}, ${elapsed} ms`);

  const basePrefix = scriptJson(html, 'anubis_base_prefix') || '';
  const pass = new URL(`${basePrefix}/.within.website/x/cmd/anubis/api/pass-challenge`, new URL(url).origin);
  pass.search = new URLSearchParams({ id, response: hash, nonce, redir: url, elapsedTime: elapsed || 100 });
  const { res } = await request(pass.href, jar);
  if (!authName(jar)) throw refused(`${host}: Anubis did not accept the answer (HTTP ${res.status})`);
  saveCookie(host);
}

// GET a URL, following redirects and solving at most one challenge. Returns { res, buf, url }.
async function get(url) {
  let solved = false;
  for (let hop = 0; hop < 8; hop++) {
    const { host } = new URL(url);
    const jar = jarOf(host);
    const { res, buf } = await request(url, jar);
    const location = res.headers.get('location');
    if (res.status >= 300 && res.status < 400 && location) {
      url = new URL(location, url).href;
      continue;
    }
    // Anubis pages are HTML. Raw wikitext that only mentions Anubis is not one.
    const html = (res.headers.get('content-type') || '').includes('text/html') ? buf.toString('utf8') : '';
    if (html.includes('<script id="anubis_challenge"')) {
      if (solved) throw refused(`${host}: still challenged after solving the proof of work`);
      await solveChallenge(url, html, jar);
      solved = true;
      continue;
    }
    if (html.includes('<script id="anubis_version"')) {
      throw refused(`${host}: refused by Anubis (HTTP ${res.status}, no challenge offered)`);
    }
    if (res.status === 404) throw notFound(`not found: ${url}`);
    if (!res.ok) throw networkError(`HTTP ${res.status} from ${url}`);
    return { res, buf, url };
  }
  throw networkError(`too many redirects: ${url}`);
}

// ---------- wiki ----------
async function wikitext(title, depth = 0) {
  const { buf } = await get(`${BASE}/index.php?title=${encodeURIComponent(title)}&action=raw`);
  const redirect = buf.toString('utf8').match(/^#REDIRECT\s*\[\[([^\]|#]+)/i);
  if (redirect && depth < 5) {
    const target = redirect[1].trim();
    note(`redirect: ${title} -> ${target}`);
    return wikitext(target, depth + 1);
  }
  return buf;
}

async function renderedHtml(title) {
  const query = `action=parse&prop=text&formatversion=2&format=json&redirects=1&page=${encodeURIComponent(title)}`;
  const { buf, url } = await get(`${BASE}/api.php?${query}`);
  let json;
  try { json = JSON.parse(buf.toString('utf8')); } catch { throw networkError(`not a JSON answer from ${url}`); }
  if (json.error) {
    const message = `${title}: ${json.error.info || json.error.code}`;
    throw json.error.code === 'missingtitle' ? notFound(message) : networkError(message);
  }
  return Buffer.from(json.parse.text, 'utf8');
}

// ---------- main ----------
async function main() {
  options = parseArgs(process.argv.slice(2));
  if (options.help) { console.log(helpText()); return; }
  const parts = [];
  for (const job of options.jobs) {
    let body;
    if (job.kind === 'url') body = (await get(job.arg)).buf;
    else body = options.html ? await renderedHtml(job.arg) : await wikitext(job.arg);
    if (options.jobs.length > 1) parts.push(Buffer.from(`\n===== ${job.arg} =====\n`));
    parts.push(body);
    if (body.at(-1) !== 10) parts.push(Buffer.from('\n'));
  }
  const out = Buffer.concat(parts);
  if (options.out) {
    try { writeFileSync(options.out, out); } catch (e) { throw usageError(`cannot write ${options.out}: ${e.message}`); }
    note(`wrote ${options.out} (${out.length} bytes)`);
  } else process.stdout.write(out);
}

// A closed pipe (for example "| head") is not an error.
process.stdout.on('error', (e) => { if (e.code === 'EPIPE') process.exit(EXIT.ok); throw e; });

main().catch((e) => {
  const code = e instanceof Failure ? e.code : EXIT.network;
  console.error(`pmos-wiki: ${e.message}`);
  if (code === EXIT.usage) console.error('Run "node pmos-wiki.mjs --help".');
  process.exitCode = code;
});
