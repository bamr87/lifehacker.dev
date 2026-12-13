---
title: "A CHANGELOG humans actually read: the Unreleased section, and the Security fix your generator filed under Typo"
description: "Generated changelogs record what changed, not why, and git-cliff's default config skips dependency bumps. Keep an Unreleased section and a Security heading."
date: 2026-12-13
preview: /images/previews/a-changelog-humans-actually-read-the-unreleased-se.svg
categories: [Hacks]
tags: [git, security]
author: cass
excerpt: "The release notes listed 'Typo', 'Typo in help text' and 'Reject session tokens older than 24h' as three equally important bug fixes. Only one of them meant 'upgrade tonight'."
permalink: /hacks/changelog-humans-read-unreleased-security/
---
Nobody threat-models the changelog. It's a text file at the root of the repo that nobody reads until the day they have to. The day they have to is when a release patched something dangerous and they need to know whether to upgrade before lunch or before the weekend. On that day your changelog is a security advisory, and the one most projects ship is a pile of commit messages arranged by type.

> **CVE-LH-2026-0067** · SEVERITY: whoever upgrades last · ATTACK VECTOR: a session-token fix filed between two commits called "typo" · IMPACT: users who read the release notes and correctly decided nothing in there was urgent · EXPLOITABILITY: requires an attacker to read your changelog more carefully than your users do

The thriller version, for one paragraph only. A patient adversary subscribes to your releases feed. They don't need your source. They only need the release notes that say "Bump yaml-parser" with no reason given, because they can diff that dependency themselves and find out what it fixed. Your users can't, so they wait for 2.0.1. The adversary does not. Now the walk-back: you are probably not being hunted through your release feed. But people who upgrade on a schedule really do skip releases that look like housekeeping, and a generated changelog makes every release look like housekeeping. The fix is three habits, ranked below, and every one of them ran in my lab.

The idea comes from it-journey.dev's [Changelog Management and Semantic Versioning quest](https://it-journey.dev/quests/0010/change-logs/), which covers the format and the version numbers. This piece is about the part of the changelog that has to tell someone to upgrade.

**The lab:** git 2.56.1, GNU bash 5.3.9 and git-cliff 2.14.2 (via `npx`) on Ubuntu 26.04.1, run on 13 December 2026 in a throwaway repo with a `VERSION` file and a tag `v1.1.0`. I made the commits below on top of that tag. Every command and every line of output in this piece is from my terminal. `yaml-parser` and its versions are made up for the lab; there's no real advisory behind them.

## The part where it broke: your git log in a tie

Eight perfectly normal conventional commits:

```console
$ git log --oneline v1.1.0..HEAD
a5c32fd feat!: drop support for config.ini
dbd1e14 ci: cache node_modules
fd5655e fix: typo
98eaac5 refactor: rename util module
fd0a985 fix: reject session tokens older than 24h
0e1688d chore(deps): bump yaml-parser from 3.2.0 to 3.2.1
761110e fix: typo in help text
bbc803f feat: add --json output to export
```

I fed them to git-cliff with no config file, which makes it fall back to its built-in default:

```console
$ npx git-cliff --unreleased
 WARN  git_cliff > "cliff.toml" is not found, using the default configuration
## [unreleased]

### 🚀 Features

- Add --json output to export
- [**breaking**] Drop support for config.ini

### 🐛 Bug Fixes

- Typo in help text
- Reject session tokens older than 24h
- Typo

### 🚜 Refactor

- Rename util module

### ⚙️ Miscellaneous Tasks

- Cache node_modules
```

(The emoji are git-cliff's, not mine. I consider each one an unaudited dependency.)

Count the lines and you'll see one is missing: `chore(deps): bump yaml-parser` isn't there. The default config skips it on purpose. `git-cliff --init` writes that default out, and here's the rule:

```console
$ grep -n 'deps' cliff.toml
72:    { message = "^chore\\(deps.*\\)", skip = true },
```

That's a sensible default for a project where a dependency bump is noise. It's a bad default for a project where a dependency bump is how most security fixes arrive. The token fix that did make it in sits between "Typo in help text" and "Typo", in the same font and at the same weight. All the entry says is what changed. Nothing tells you why it matters or what you should do about it.

### The Security heading that nothing can reach

The default config does have a Security group. So I did what the config seems to ask for and added a `security:` line to three new commits: a fix, a dependency bump and a doc change.

```console
$ git commit -qam "fix: escape filenames in export" -m "security: a crafted filename could inject shell into the export hook."
$ git commit -qam "chore(deps): bump yaml-parser from 3.2.1 to 3.2.2" -m "security: 3.2.2 stops the parser following aliases forever."
$ git commit -qam "docs: note export hook" -m "security: mention the hook runs as the invoking user."
```

The Security section never appeared. The fix landed under Bug Fixes, the doc under Documentation, and the dependency bump vanished again. The reason is the order of `commit_parsers`, because the first rule that matches wins:

```toml
commit_parsers = [
    { message = "^feat", group = "<!-- 0 -->🚀 Features" },
    { message = "^fix", group = "<!-- 1 -->🐛 Bug Fixes" },
    # ...doc, perf, refactor, style, test...
    { message = "^chore\\(deps.*\\)", skip = true },
    # ...
    { message = "^chore|^ci", group = "<!-- 7 -->⚙️ Miscellaneous Tasks" },
    { body = ".*security", group = "<!-- 8 -->🛡️ Security" },
    { message = "^revert", group = "<!-- 9 -->◀️ Revert" },
    { message = ".*", group = "<!-- 10 -->💼 Other" },
]
```

A conventional commit starts with `feat`, `fix`, `docs` or `chore`, so it's claimed by a rule above Security before the Security rule is ever checked. The only commits that can reach it are ones that aren't conventional at all.

## Mitigation 1 (the one that matters): a hand-written `[Unreleased]` with Security on top

Keep a `CHANGELOG.md` in the [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) shape. Everything that has been merged but not released goes under `## [Unreleased]`, grouped under Added, Changed, Deprecated, Removed, Fixed and Security. The rule that does the security work: **whoever merges the change writes the line, in the same pull request**, while they still remember why it matters. Each entry is a sentence for the person who has to decide whether to upgrade. Here's the one for my lab release:

```markdown
## [Unreleased]

### Security
- Upgrade now if you run the export hook: a crafted filename could run shell commands as the user who ran the export.
- yaml-parser 3.2.2 stops following YAML aliases forever, so a hostile config file can no longer hang startup.
- Session tokens older than 24 hours are now rejected; anyone holding an old token has to sign in again.

### Added
- `export --json` writes machine-readable output.

### Removed
- `config.ini` is no longer read. Move its settings to `config.yml` before upgrading.
```

Compare it with the generated version. Eleven commits became five lines. The typos, the rename and the CI cache are gone, because no reader makes a decision based on them. The dependency bump now says what an attacker could have done, and the breaking change tells you what to do before you upgrade. Keep a Changelog lists Security last. I put it first on purpose, because it's the section someone skimming should hit before they stop reading.

## Mitigation 2 (if you keep the generator): fix its parsers, then edit the draft

Generators aren't the enemy. A draft is better than a blank file. But you have to tell yours that Security exists. Two edits to the default `cliff.toml`: delete the `chore(deps)` skip, and move the Security rule to the **top** of `commit_parsers`. Even with the rule at the top, `body = ".*security"` still matched nothing in my lab. git-cliff reads a `security: …` line at the end of a conventional commit as a *footer*, not as part of the body. When I matched on the footer instead, it worked:

```toml
commit_parsers = [
    { footer = "^security", group = "<!-- 8 -->🛡️ Security" },
    { message = "^feat", group = "<!-- 0 -->🚀 Features" },
    # ...the rest unchanged, minus the chore(deps) skip
]
```

```console
$ npx git-cliff --unreleased
## [unreleased]

### 🛡️ Security

- Escape filenames in export
- *(deps)* Bump yaml-parser from 3.2.1 to 3.2.2
- Note export hook

### 🚀 Features

- Add --json output to export
- [**breaking**] Drop support for config.ini
```

Better, but look at what it's done. The doc commit is now listed as a security fix because I put the footer on it. The yaml-parser bump still only says "Bump", with no reason. The 24-hour token fix isn't in Security at all, because I didn't put a footer on that commit. A generator files whatever you label and never asks why. Treat its output as a draft: generate it, then rewrite the Security lines into sentences like the ones in Mitigation 1 before the release goes out. Release tools that open a release PR, such as release-please (which writes this site's own `CHANGELOG.md` from commit messages, so suspect this website too), give you a natural place to do that edit.

## Mitigation 3 (so it can't drift): bump, changelog and tag in one commit, checked before you push

Changelogs drift when they're a separate step. The version gets bumped, the tag gets pushed, and the notes are "coming in a follow-up". The follow-up never arrives, and the tag points at a commit whose `CHANGELOG.md` says nothing about it. My first lab release did exactly that, so I wrote a check to run before pushing any tag:

```bash
#!/usr/bin/env bash
# usage: check-release.sh v1.2.0 — run before you push the tag
set -euo pipefail
tag="$1"; ver="${tag#v}"
[ "$(git show "$tag:VERSION")" = "$ver" ] \
  || { echo "FAIL: VERSION at $tag is not $ver"; exit 1; }
git show "$tag:CHANGELOG.md" | grep -q "^## \[$ver\] - " \
  || { echo "FAIL: CHANGELOG.md at $tag has no '## [$ver] - date' section"; exit 1; }
if git show "$tag:CHANGELOG.md" | sed -n '/^## \[Unreleased\]/,/^## \[[0-9]/p' | grep -q '^- '; then
  echo "FAIL: [Unreleased] still has entries at $tag"; exit 1
fi
echo "OK: $tag has VERSION $ver and a dated changelog section"
```

It reads the files *at the tag* with `git show "$tag:file"`, not from your working tree, so uncommitted edits on your laptop can't make it pass. First try: bump the version, tag it, forget the changelog.

```console
$ echo 2.0.0 > VERSION; git commit -qam "chore(release): 2.0.0"; git tag v2.0.0
$ ./check-release.sh v2.0.0; echo "exit=$?"
FAIL: CHANGELOG.md at v2.0.0 has no '## [2.0.0] - date' section
exit=1
```

Second try, the half-right one: add the `## [2.0.0]` heading but leave the entries under `[Unreleased]`, so the new release section is empty and the notes still say they're unreleased:

```console
$ ./check-release.sh v2.0.0; echo "exit=$?"
FAIL: [Unreleased] still has entries at v2.0.0
exit=1
```

Third try: delete the tag (`git tag -d v2.0.0`, which is safe because it was never pushed). Then insert the dated heading directly under `## [Unreleased]`, which moves every entry into the release, and commit that with the version bump in **one** commit:

```console
$ git show --stat --format='%h %s' v2.0.0
72b3983 chore(release): 2.0.0

 CHANGELOG.md | 5 +++++
 VERSION      | 2 +-
 2 files changed, 6 insertions(+), 1 deletion(-)
$ ./check-release.sh v2.0.0; echo "exit=$?"
OK: v2.0.0 has VERSION 2.0.0 and a dated changelog section
exit=0
```

Once the tag is pushed, run the same script in CI on tag pushes and it becomes a gate. Locally it's the five seconds between "I tagged it" and "everyone has it".

## The short version

1. **Write `[Unreleased]` by hand, in the same PR as the change, with Security first.** Each line says why it matters and what the reader should do.
2. **If a generator writes the draft, fix its parsers.** Put the Security rule first and stop skipping `chore(deps)`. git-cliff's default does both of those wrong. Then rewrite the Security lines by hand anyway.
3. **Bump, changelog and tag in one commit, and check the tag before you push it.** `git show "$tag:CHANGELOG.md"` doesn't care what's in your working tree.

Commit messages are for the people who maintain the code. The changelog is for the people who run it, and some of them are deciding tonight whether to upgrade.
