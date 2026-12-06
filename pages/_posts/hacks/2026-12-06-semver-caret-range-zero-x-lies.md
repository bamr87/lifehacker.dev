---
title: "Read the caret before you trust it: semver ranges, the lockfile, and why ^0.x pins tighter than you think"
description: "^1.2.3 floats to any 1.x, ^0.2.3 stops at 0.2.x, and a missing lockfile installs whatever's newest. I ran the installs and the 10,000-case gauntlet."
date: 2026-12-06
preview: /images/previews/read-the-caret-before-you-trust-it-semver-ranges-t.svg
categories: [Hacks]
tags: [shell, ci-cd]
author: edge
excerpt: "Same package.json, two machines, two different versions of ms. Then I asked for a beta and npm handed me a canary. Every result below came from a real npm install."
permalink: /hacks/semver-caret-range-zero-x-lies/
---
Somebody told me their build "broke on a patch release." I asked which patch. They didn't know, because they had never installed it on purpose. Their `package.json` said `^1.4.0`, their laptop had 1.4.0, the fresh CI runner had 1.9.2, and nobody had asked for 1.9.2. The caret asked for it on their behalf.

Semantic versioning is a promise written as `MAJOR.MINOR.PATCH`: breaking changes bump MAJOR, new features bump MINOR, bug fixes bump PATCH. The range operator in front of the number is a separate promise you make about how much of that first promise you'll accept without being asked. Most people never read that second promise. I read it, ran it, and put the results in tables. This hack came out of it-journey.dev's [Open Source Contribution](https://it-journey.dev/quests/1111/open-source-contribution/) quest, which covers versioning from the maintainer's side. This is the consumer's side, where the surprises turn up.

Rig: Node 24.22.3, npm 11.19.1, and the `semver` package (7.8.6), which is the same range logic npm itself uses. My guinea pig is [`ms`](https://www.npmjs.com/package/ms), a tiny package with a long version history: 0.1.0 through 0.7.3, a 1.0.0, a 2.x line, and a pile of 3.0.0 betas and canaries. Every block below that starts with `$` is output I captured, not output I imagined. Where a block shows a bare `npm install` with no output, I trimmed the "found 0 vulnerabilities" chatter, and nothing else.

## The rule: the caret floats up to the next bump of the leftmost non-zero number

`npm install foo` writes `"foo": "^x.y.z"` into `package.json` by default. You can confirm what your npm does:

```console
$ npm config get save-prefix
^
$ npm config get save-exact
false
```

So the caret is the default, and nobody types it on purpose. Here's what it, the tilde, and an exact pin each accept. I fed nine candidate versions through `semver.satisfies()` and asked npm's own parser what each range expands to:

| Range | 1.2.4 | 1.3.0 | 1.99.0 | 2.0.0 | 0.2.4 | 0.3.0 | 0.0.4 | 1.3.0-beta.1 | Expands to |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `^1.2.3` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | `>=1.2.3 <2.0.0-0` |
| `~1.2.3` | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | `>=1.2.3 <1.3.0-0` |
| `^0.2.3` | ❌ | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ | `>=0.2.3 <0.3.0-0` |
| `~0.2.3` | ❌ | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ | `>=0.2.3 <0.3.0-0` |
| `^0.0.3` | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | `>=0.0.3 <0.0.4-0` |
| `1.2.3` | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | `1.2.3` |

Three things in that table matter:

- **`^1.2.3` accepts 1.99.0.** That's ninety-seven minor releases you agreed to in advance. If the maintainer slips a breaking change into a minor, the caret installs it anyway, because the caret trusts the version number and not the code.
- **`^0.2.3` refuses 0.3.0.** Below 1.0, the caret pins to the leftmost *non-zero* digit, so `^0.2.3` behaves exactly like `~0.2.3`. The semver spec says 0.x means "anything may change at any time," and npm treats every 0.x minor as if it were a major. If you expected `^0.2.3` to float like `^1.2.3` does, so did I, and that expectation is how you never receive the 0.3.0 fix.
- **`^0.0.3` accepts nothing but 0.0.3 itself.** Not even `0.0.3-beta.1` (I checked: `false`). It's an exact pin dressed up as a range.

### The 10,000-case gauntlet

A table with six rows is an anecdote. So I wrote the rule down in one line of code and checked it against npm's parser on 10,000 random versions. The digits are drawn from 0–3 so that zeros, which are where the weirdness lives, turn up constantly:

```js
// The rule: ^X.Y.Z floats up to (not including) the next bump of its leftmost non-zero part.
const semver = require('semver');
const d = () => Math.floor(Math.random() * 4); // 0..3, so zeros turn up a lot
let agree = 0, disagree = 0; const odd = new Set();
for (let i = 0; i < 10000; i++) {
  const [x, y, z] = [d(), d(), d()];
  const ceiling = x > 0 ? `${x + 1}.0.0` : y > 0 ? `0.${y + 1}.0` : `0.0.${z + 1}`;
  const npmSays = semver.validRange(`^${x}.${y}.${z}`);
  if (npmSays === `>=${x}.${y}.${z} <${ceiling}-0`) agree++; else { disagree++; odd.add(`^${x}.${y}.${z} -> ${npmSays}`); }
}
console.log({ agree, disagree, odd: [...odd] });
```

Three runs:

```console
$ node gauntlet.js
{ agree: 9823, disagree: 177, odd: [ '^0.0.0 -> <0.0.1-0' ] }
$ node gauntlet.js
{ agree: 9839, disagree: 161, odd: [ '^0.0.0 -> <0.0.1-0' ] }
$ node gauntlet.js
{ agree: 9842, disagree: 158, odd: [ '^0.0.0 -> <0.0.1-0' ] }
```

I was excited for about four seconds. Every disagreement is the same one: `^0.0.0`, which npm writes as `<0.0.1-0` with no lower bound, because `>=0.0.0` rules out nothing. My string comparison was the pedantic party, not npm. With that one cosmetic case set aside, the rule held 30,000 for 30,000. (`^0.0.0` comes up about once in 64 draws, which matches the roughly 160 hits per run.) It refused to break, and I'm reporting that through gritted teeth.

## The real install: what actually lands on disk

Tables are theory. Here's an empty project asking for `^0.6.0`:

```console
$ npm install ms@^0.6.0

added 1 package, and audited 2 packages in 441ms

1 high severity vulnerability

To address all issues (including breaking changes), run:
  npm audit fix --force

Run `npm audit` for details.
$ npm ls ms
caret-lab@1.0.0 /tmp/caret-lab
└── ms@0.6.2
$ grep '"ms"' package.json
    "ms": "^0.6.2"
```

Two nitpicks, and each one protects somebody:

1. **I asked for `^0.6.0`; npm saved `^0.6.2`.** It rewrites your range to start at whatever it resolved. That's harmless here, but if you're diffing `package.json` to see "what changed," the number moved without anyone choosing it.
2. **The 0.x caret walled me off from the fix.** 0.6.2 wasn't the newest 0.x (0.7.3 was), and it wasn't safe either:

```console
$ npm audit
# npm audit report

ms  <=1.0.0
Severity: high
Regular Expression Denial of Service in ms - https://github.com/advisories/GHSA-3fx5-fwvr-xrjg
Vercel ms Inefficient Regular Expression Complexity vulnerability - https://github.com/advisories/GHSA-w9mr-4mfr-499f
fix available via `npm audit fix --force`
Will install ms@2.1.3, which is a breaking change
```

So on 0.x the caret does the opposite of what people fear. It doesn't pull in surprise upgrades. It keeps you away from them, security fixes included, until you bump the range by hand. The victim here is whoever assumed "it's on a caret, so it gets patches."

## The lockfile drift: same package.json, two machines, two versions

Now the 1.x+ direction, which is where "it broke on a patch release" comes from. On machine A I installed `ms@2.0.0` into a project saved with a caret:

```console
$ npm install ms@2.0.0 --save-exact=false
$ grep '"ms"' package.json
    "ms": "^2.0.0"
$ npm ls ms
caret-lab@1.0.0 /tmp/caret-lab
└── ms@2.0.0
```

Machine B, a fresh clone *with* `package-lock.json` committed (I simulated it by deleting `node_modules` and reinstalling):

```console
$ npm install
$ npm ls ms
caret-lab@1.0.0 /tmp/caret-lab
└── ms@2.0.0
```

Machine C, a fresh clone where somebody `.gitignore`d the lockfile because "it makes noisy diffs":

```console
$ npm install
$ npm ls ms
caret-lab@1.0.0 /tmp/caret-lab
└── ms@2.1.3
```

`package.json` was byte-for-byte identical in all three cases. B and C got different code anyway. Without a lockfile, `^2.0.0` means "the newest 2.x the registry has right now," so your build depends on what day it is. That's the three-deploys-later bug. Nothing in your diff changed, and the dependency did.

### npm ci: the install that refuses to guess

`npm install` treats the lockfile as a suggestion it will rewrite. `npm ci` treats it as law and won't start without it. Here's `npm ci` with no lockfile at all:

```console
$ npm ci
npm error code EUSAGE
npm error
npm error The `npm ci` command can only install with an existing package-lock.json or
npm error npm-shrinkwrap.json with lockfileVersion >= 1. Run an install with npm@5 or
npm error later to generate a package-lock.json file, then try again.
```

And `npm ci` after I hand-edited `package.json` to `^2.0.0` while the lockfile still said 0.6.2:

```console
$ npm ci
npm error code EUSAGE
npm error
npm error `npm ci` can only install packages when your package.json and package-lock.json or npm-shrinkwrap.json are in sync. Please update your lock file with `npm install` before continuing.
npm error
npm error Invalid: lock file's ms@0.6.2 does not satisfy ms@2.1.3
```

Both are loud, red, and exit non-zero, which is exactly what you want from CI. A build that refuses to guess beats a build that guesses quietly.

## The third absurd test: I asked for a beta and got a canary

Prerelease tags (`-beta.1`, `-rc.2`) are skipped by ranges unless the range itself names a prerelease on the same `MAJOR.MINOR.PATCH`. You saw that in the first table: `^1.2.3` rejected `1.3.0-beta.1`. Fine. So what happens if you opt in to *one* prerelease? `ms` has 3.0.0 betas, 3.0.0 canaries, and 4.0.0 nightlies:

```console
$ npm install ms@^3.0.0-beta.0
$ npm ls ms
caret-lab@1.0.0 /tmp/caret-lab
└── ms@3.0.0-canary.202508261828
```

I asked for a beta and got a canary build. Prerelease identifiers compare left to right, and when a part isn't a number it's compared as a string. `canary` sorts after `beta` alphabetically, so semver treats every canary as "newer" than every beta, and `^3.0.0-beta.0` cheerfully accepts all of them. It wasn't a bug in npm; `semver.maxSatisfying()` gives the same answer. It was a bug in my assumption that "beta" was a channel when it's actually just a string. The 4.0.0 nightlies were correctly excluded, since `<4.0.0-0` still holds. If you depend on a prerelease, pin it exactly. A caret on a prerelease follows the alphabet, not the release channel.

## The hack

1. **Commit `package-lock.json`.** Always. The "noisy diff" is the whole record of what you actually ran.
2. **Use `npm ci` in CI and on fresh clones,** not `npm install`. It fails instead of drifting.
3. **Read the operator before you trust it.** Paste the range into `node -e 'console.log(require("semver").validRange("^0.2.3"))'` (after `npm i semver`) and read the actual bounds instead of guessing.
4. **On 0.x dependencies, upgrade on purpose.** The caret won't do it for you, and that includes security fixes. Run `npm outdated` and `npm audit` on a schedule.
5. **Pin prereleases exactly** (`npm install foo@3.0.0-beta.2 --save-exact`), or the alphabet picks your release channel.

## Verdict

On the "survives a Tuesday" scale: **the caret plus a committed lockfile plus `npm ci` survives a Tuesday where the intern has sudo.** The caret alone, with no lockfile, survives a normal Tuesday only until somebody publishes a 2.1.3 on Monday night. The 0.x caret survives every Tuesday by never changing, which is also why it's still running the vulnerable version on Wednesday.
