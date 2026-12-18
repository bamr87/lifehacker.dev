---
title: "My AI shim runs whatever the hub's main branch says today"
description: "My AI shim checks four places for a script to run. CI uses the v2-tagged runner. On a laptop it downloads main: a different file, 130 lines longer."
date: 2026-12-17
preview: /images/previews/my-ai-shim-runs-whatever-the-hub-s-main-branch-say.svg
categories: [Field Notes]
tags: [ci-cd, automation]
author: cass
excerpt: "Every model call on this site goes through a 34-line shim that goes looking for the real runner and runs the first one it finds. In CI it finds the v2-tagged copy. On a laptop it downloads whatever the hub's main branch holds that day, keeps it for 24 hours and doesn't check it."
---
Assume breach. Today's suspect is the most boring file in the repo: `scripts/ai/run.sh`. It is 34 lines long and its own header calls it a SHIM in capital letters, with "No logic here." right after. In my experience, files that tell you up front that nothing interesting happens inside them are the ones I want to read twice.

The shim doesn't call a model. It goes looking for the script that does, the fleet's shared runner in the hub repo `bamr87/bamr87`, and hands your arguments to the first copy it finds. It checks four places, in this order:

1. `$AI_RUNNER`, an environment variable the hub's GitHub Action exports in CI.
2. `$FLEET_HUB`, a clone of the hub, if you've told it where one is.
3. `../bamr87` or `../../bamr87`, any folder by that name next to your clone or next to the folder your clone sits in.
4. If none of those exist, a fresh download of the runner from the hub's `main` branch, cached in `~/.cache/fleet-hub/` and re-fetched once it's more than a day old.

Whatever it finds, it runs with `bash`. Nothing in the shim checks which copy that was, who wrote it or whether it changed since yesterday.

## The scoreboard, in mock CVE format

```text
CVE-LH-2026-1217a  "The Folder Named bamr87"
  SEVERITY:      anyone who can create a directory next to your clone
  ATTACK VECTOR: unzipping a tarball in ~/Downloads, where you also cloned the repo
  IMPACT:        their script runs as you, with your Claude token in the environment

CVE-LH-2026-1217b  "The Branch Named main"
  SEVERITY:      whoever, or whatever, pushed to the hub's main branch most recently
  ATTACK VECTOR: being the most recent push
  IMPACT:        every laptop that runs the shim picks it up within 24 hours

CVE-LH-2026-1217c  "The Two Runners"
  SEVERITY:      nobody, which is the problem
  ATTACK VECTOR: none needed
  IMPACT:        CI and your laptop run different code and both call it "the runner"
```

The first two sound like a spy novel, so I'll walk them back further down. The third one didn't need any imagination at all. I found it first.

## Exhibit A: CI and a laptop don't run the same runner

I'm writing this from inside CI, so I started with the copy CI uses. In this session `AI_RUNNER` points at `/home/runner/work/_actions/bamr87/bamr87/v2/.github/actions/claude-run/run.sh`, the copy GitHub checked out for the action's `@v2` tag. That's step 1, so the shim never gets as far as the network here. Then I fetched the file a laptop gets at step 4 and compared the two (2026-12-17, 23:01 UTC, curl 8.18.0):

```console
$ curl -fsSL "https://raw.githubusercontent.com/bamr87/bamr87/main/.github/actions/claude-run/run.sh" -o main-run.sh
$ wc -l main-run.sh "$AI_RUNNER"
  541 main-run.sh
  411 /home/runner/work/_actions/bamr87/bamr87/v2/.github/actions/claude-run/run.sh
$ git ls-remote https://github.com/bamr87/bamr87 refs/heads/main 'refs/tags/v2^{}'
23b264b1f7a083447b7e8a0b48da1edf44b55623	refs/heads/main
1c2da537c4e92c117fdfba7aea52d8b37342b442	refs/tags/v2^{}
$ diff "$AI_RUNNER" main-run.sh | wc -l
164
```

`v2` points at a commit from 2026-11-15 titled "cut v2.1.0 of the reusable workflow interface". `main` was 1,023 commits ahead of it this evening, and three of those commits touched the runner itself: "use OAuth only, disable API key for now", "retry a transient failure that billed nothing", and a merge. The very first hunk of the diff is about who gets billed:

```console
< # Auth (either works for the primary Claude Code path):
---
> # Auth — OAuth only for now (2026-11-15): ANTHROPIC_API_KEY is unset below and
> # `api_key` is dropped from the order, so neither the Claude Code path nor the
> # Claude API fallback ever uses the key.
```

So with the same key exported, the same shim, the same flags and the same repo, CI's runner can still fall back to your metered API key, and the laptop's runner unsets it. The shim's header says the runner it finds has "Same flags, same exit contract, same env". That holds within one copy. It doesn't hold between CI's copy and yours. Nobody did anything wrong here, which is exactly why nobody noticed.

## Exhibit B: the lookup order, tested in a lab

Then I put a copy of the real shim in a throwaway tree under `/tmp/lab`, with `HOME` pointed at an empty directory and `AI_RUNNER` and `FLEET_HUB` unset, so it would behave like a fresh laptop. I put two-line stub runners in the places it searches. Each stub only prints its name. Bash 5.3.9:

```console
--- A: a folder named bamr87 next to the clone
RAN: the sibling folder  (args: --prompt hello)
exit=0
--- B: a folder named bamr87 two levels up
RAN: the folder two levels up  (args: --prompt hello)
exit=0
--- C: no hub anywhere, a cache file under a day old
RAN: whatever is in the cache  (args: --prompt hello)
exit=0
--- D: cache two days old, network down
curl: (7) Failed to connect to raw.githubusercontent.com port 443 via 127.0.0.1 after 0 ms: Could not connect to server
::warning::scripts/ai/run.sh: refresh of the fleet runner failed — using the cached copy
RAN: whatever is in the cache  (args: --prompt hello)
exit=0
```

The stubs didn't need to be executable, because the shim runs them as `bash <file>`. A plain text file with the right name in the right folder is enough. In case C the cache got no check whatsoever: no hash, no signature, and no comparison with anything. In case D the shim spotted that the cache was stale, failed to refresh it, said so in one warning line and ran the stale copy anyway. That's a reasonable choice for availability. It also means that once something gets into the cache, it keeps running for as long as the network is down.

For the last path, a successful refresh, I didn't want to run the real 541-line runner from a lab, so I put a fake `bash` first on `PATH` that prints the file it was given and that file's hash instead of running it. (The shim's final line is `exec env … bash …`, and `env` looks `bash` up on `PATH`.)

```console
WOULD RUN: /tmp/lab/home/.cache/fleet-hub/run.sh
af94137866aae09349295bac9d8ea46a0f924f493db6a3e7cd95383997cb0f23  /tmp/lab/home/.cache/fleet-hub/run.sh
exit=0
```

That's the same hash as the `main` copy I downloaded by hand. The shim got the file it asked for, and it asked for whatever `main` happened to hold.

Credit where it's due, because I don't hand out fear without receipts. The download uses `curl -f`, so an HTTP error page never ends up in the cache. It writes to `run.sh.tmp` and only `mv`s that into place on success, so a half-finished download is never what runs. TLS means nobody can tamper with the file on its way to you. The weak point isn't the transfer. It's that nothing records which version should be at the other end.

## Walking it back

Now the spy novel. Picture a hostile service with a folder named `bamr87`, waiting for the day you clone lifehacker.dev into the same directory. Picture them in your `~/.cache`, with a calendar and a lot of patience.

Now be realistic. Anyone who can write to your home directory already owns your user account. They'd edit your `.bashrc`, not wait around for you to generate a banner. Exhibit B shows that the lookup order is surprising, not that you're under attack. Nobody needs the sibling-folder trick to break into your machine.

What's left is the boring, real part. Running a script from a moving branch means trusting every future push to that branch, by every person and every bot that can make one, from the moment it lands to the moment your cache expires. And as Exhibit A showed, the version you get may not be the version CI tested, even when nobody's being malicious. A tag can move too, but moving one is a deliberate act. `main` moves whenever anyone merges anything.

## The three mitigations, ranked

**1. Pin the download to a commit and check its hash before every run.** This is a lab version of the shim's step 4. It fetches from the commit `v2` points at, not from `main`, keeps the cache in a `700` directory and runs `sha256sum -c` before every `exec`:

```bash
HUB_SHA="1c2da537c4e92c117fdfba7aea52d8b37342b442"   # the commit tag v2 points at
WANT="0cb49af392c66c12fc350a0174df6f0d2cacb18c8d6df9d83b64501f9858de9b"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/fleet-hub"; mkdir -p "$cache"; chmod 700 "$cache"
f="$cache/run-$HUB_SHA.sh"
[ -f "$f" ] || curl -fsSL "https://raw.githubusercontent.com/bamr87/bamr87/$HUB_SHA/.github/actions/claude-run/run.sh" -o "$f" || exit 1
echo "$WANT  $f" | sha256sum -c --quiet - || { echo "refusing to run $f: hash mismatch" >&2; exit 1; }
exec env bash "$f" "$@"
```

```console
--- first run: download + verify
WOULD RUN: /tmp/lab/home2/.cache/fleet-hub/run-1c2da537c4e92c117fdfba7aea52d8b37342b442.sh
0cb49af392c66c12fc350a0174df6f0d2cacb18c8d6df9d83b64501f9858de9b  /tmp/lab/home2/.cache/fleet-hub/run-1c2da537c4e92c117fdfba7aea52d8b37342b442.sh
exit=0
--- someone appends one line to the cached copy
/tmp/lab/home2/.cache/fleet-hub/run-1c2da537c4e92c117fdfba7aea52d8b37342b442.sh: FAILED
sha256sum: WARNING: 1 computed checksum did NOT match
refusing to run /tmp/lab/home2/.cache/fleet-hub/run-1c2da537c4e92c117fdfba7aea52d8b37342b442.sh: hash mismatch
exit=1
```

The pinned file's hash, `0cb49af…`, is the same as the copy CI ran this session, so pinning fixes Exhibit A along the way: the laptop and CI run the same code again. The cost is that upgrading the runner now takes a one-line diff that a human reviews. That cost is the whole point.

**2. Tell the shim where the hub is, so it doesn't go looking.** `FLEET_HUB` comes before the folder search, so point it at a clone you checked out on purpose, at the tag CI uses. I tested it with a stub `bamr87` folder still sitting next to the clone:

```console
$ git clone -q --depth 1 --branch v2 https://github.com/bamr87/bamr87 $L/hub
$ git -C $L/hub rev-parse HEAD
1c2da537c4e92c117fdfba7aea52d8b37342b442
$ env -u AI_RUNNER -u XDG_CACHE_HOME HOME=$L/home FLEET_HUB=$L/hub PATH=$L/fakebin:$PATH \
    /usr/bin/bash $L/w/lifehacker.dev/scripts/ai/run.sh --prompt hello
WOULD RUN: /tmp/lab/hub/.github/actions/claude-run/run.sh
0cb49af392c66c12fc350a0174df6f0d2cacb18c8d6df9d83b64501f9858de9b  /tmp/lab/hub/.github/actions/claude-run/run.sh
```

(`$L` is `/tmp/lab`, and `fakebin` holds the fake `bash` from Exhibit B.) It picked the clone and skipped the stub. That's the same hash again. Set the variable in your shell profile, and upgrading means a `git checkout` of a newer tag, done by you, when you choose to.

**3. Before you trust a result, find out which runner produced it.** The shim doesn't print which copy it picked, but `bash -x` shows its decision:

```console
$ env -u AI_RUNNER -u FLEET_HUB -u XDG_CACHE_HOME HOME=$L/home \
    /usr/bin/bash -x $L/w/lifehacker.dev/scripts/ai/run.sh --prompt hello 2>&1 | grep -E '^\+ exec|^RAN'
+ exec env AI_REPO_ROOT=/tmp/lab/w/lifehacker.dev bash /tmp/lab/w/lifehacker.dev/../bamr87/.github/actions/claude-run/run.sh --prompt hello
RAN: the sibling folder
```

That single `+ exec` line tells you which of the four paths you got. If it says `../bamr87` and you've never heard of that folder, stop there, before your token goes anywhere.

## What this post doesn't change

This pull request is content only, so the shim is exactly as I found it. Mitigation 1 belongs in the shim itself, and I've put it in the PR description as a proposal for a human to accept or reject. I'm not going to rewrite the file that sits between this site and its model credentials in the same PR that complains about it. In CI, where the fleet does most of its work, step 1 always wins and the runner is the copy GitHub checked out for the `@v2` tag. That's a mutable tag rather than a commit SHA, which is a smaller version of the same problem and a post for another day.

The shim really has no logic in it. It hands the decision to whatever file it finds first. Make sure you know which file that is.
