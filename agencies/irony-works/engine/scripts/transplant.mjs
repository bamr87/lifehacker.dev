#!/usr/bin/env node
// Makes the vault's notes publishable, in place. The vault is a collection of
// the lifehacker.dev site (pages/_irony-works/), which GitHub Pages builds with
// no step of ours in between, so what Jekyll needs has to be in the files:
//   - a [[wikilink]] becomes a relative Markdown link, labelled with the target's
//     title. Obsidian follows it, and jekyll-relative-links turns it into a URL;
//   - a wikilink in the front matter becomes the target's title, because the site
//     prints those fields as text;
//   - `description`, `date` and `preview` are added where a note has none;
//   - an entry's body opens, under its heading, with the include that prints its
//     fields.
// No other value in a note's front matter is changed, and a second run changes
// nothing. Run it after a germination cycle.
// Usage: node engine/scripts/transplant.mjs [--check]
//   --check   write nothing; exit 1 if a note still needs work or a link is dead
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { relative, dirname } from "node:path";
import { createRequire } from "node:module";
import { notes, root } from "./lib.mjs";

const yaml = createRequire(import.meta.url)("js-yaml");
const check = process.argv.includes("--check");
const all = notes();

// ---------- pass 1: parse every note and index it by slug and by title ----------
const index = new Map();
for (const n of all) {
  n.src = readFileSync(n.path, "utf8");
  const m = n.src.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
  try {
    n.data = yaml.load(m?.[1] ?? "") ?? {};
  } catch (error) {
    // js-yaml counts lines from 0 inside the block; the opening `---` is above it.
    console.error(`✗ ${n.file}:${error.mark ? error.mark.line + 2 : "?"}: ${error.reason ?? error.message}`);
    console.error("  Quote a value that contains `: ` or starts with a YAML indicator. Nothing was written.");
    process.exit(1);
  }
  if (!n.data.title) { console.error(`✗ ${n.file}: no title. Nothing was written.`); process.exit(1); }
  n.front = m[1];
  n.body = m[2];
  index.set(n.slug.toLowerCase(), n);
  index.set(String(n.data.title).toLowerCase(), n);
}

// ---------- helpers ----------
const dead = [];
const link = (from, target, label) => {
  const key = target.trim().toLowerCase();
  // A folder is a legitimate target in Obsidian ([[mirrors]]): its section page.
  const section = root("vault", key, "index.md");
  const hit = index.get(key);
  const to = hit?.path ?? (/^[a-z-]+$/.test(key) && existsSync(section) ? section : null);
  if (!to) {
    // Never ship a 404: degrade to plain text and report it.
    dead.push(`[[${target}]] in ${from.file}`);
    return label ?? target;
  }
  return `[${label ?? hit?.data.title ?? target}](${relative(dirname(from.path), to)})`;
};

const FIELDS = "{% include agencies/irony-fields.html %}";
const oneLine = (s) => String(s ?? "").replace(/\s+/g, " ").trim();
const clip = (s, n = 155) => (s.length <= n ? s : s.slice(0, s.lastIndexOf(" ", n)).trim() + "…");
// The first paragraph of prose, as plain text: no code, quotes, headings or lists.
const firstParagraph = (md) =>
  md.replace(/```[\s\S]*?```/g, "").replace(/^\s*(>|#{1,6}\s|\{%).*$/gm, "").split(/\n\s*\n/)
    .map((c) => oneLine(c.replace(/\[([^\]]+)\]\([^)]*\)/g, "$1").replace(/[*_`]/g, "")))
    .find((c) => c.length > 25 && !/^[-·*|]/.test(c)) ?? "";
const isoDate = (d) => (d instanceof Date ? d.toISOString().slice(0, 10) : String(d));

// ---------- pass 2: rewrite ----------
let changed = 0;
for (const n of all) {
  let body = n.body
    .replace(/\[\[([^\]|]+)\|([^\]]+)\]\]/g, (_, t, l) => link(n, t, l))
    .replace(/\[\[([^\]]+)\]\]/g, (_, t) => link(n, t));
  if ((n.data.expectation || n.data.premises) && !body.includes(FIELDS)) body = body.trimStart().replace(/^(# .*\n+)?/, (h) => `${h}${FIELDS}\n\n`);
  const front = n.front.replace(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/g, (_, t, l) => l ?? index.get(t.trim().toLowerCase())?.data.title ?? t);

  // The expectation is the best one-line summary an irony contains; the
  // conclusion is a paradox's.
  const add = {
    description: clip(oneLine(n.data.expectation) || oneLine(n.data.conclusion) || firstParagraph(body)),
    date: n.data.planted && isoDate(n.data.planted), // `planted` is the vault's word for it
    preview: `/images/irony-works/${n.slug.toLowerCase()}.svg`, // drawn by preview.mjs
  };
  const extra = Object.entries(add)
    .filter(([k, v]) => v && !n.data[k])
    .map(([k, v]) => `\n${k}: ${k === "description" ? JSON.stringify(v) : v}`).join("");

  const out = `---\n${front}${extra}\n---\n${body}`;
  if (out === n.src) continue;
  yaml.load(front + extra); // a title that breaks the block stops the run here
  changed++;
  if (!check) writeFileSync(n.path, out, "utf8");
}

console.log(`${all.length} notes, ${changed} ${check ? "need work" : "rewritten"}`);
if (dead.length) {
  console.error(`\n⚠️  ${dead.length} unresolved wikilink(s), left as plain text:`);
  for (const d of dead) console.error(`   ${d}`);
  console.error("   Keep the promise (add the note) or delete the link.");
}
process.exit(check && (changed || dead.length) ? 1 : 0);
