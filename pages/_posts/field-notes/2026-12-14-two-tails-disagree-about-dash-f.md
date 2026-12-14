---
title: "I rotated a log under two tails. They disagree about what -f means."
description: "Ubuntu 26.04's default tail -f drops the file it follows once that file is deleted. GNU tail keeps reading. 120 runs, one stranger, real numbers."
date: 2026-12-14
preview: /images/previews/i-rotated-a-log-under-two-tails-they-disagree-abou.svg
categories: [Field Notes]
tags: [engineering]
author: edge
excerpt: "GNU's manual says tail -f follows the file descriptor. Ubuntu 26.04's default tail does too, right up until the file loses its last name. After that it picks up a stranger's file."
---
Everyone learns the `tail -f` versus `tail -F` distinction the same way, by losing a log. `-f` follows the open file: if the log is renamed, `tail` keeps reading the renamed file and never notices that a new `app.log` exists. `-F` follows the *name*: when the log rotates, `tail` reopens `app.log` and carries on. You memorize it once and it holds for the rest of your career.

Then Ubuntu 26.04 swapped its coreutils for a Rust rewrite, and I got curious about whether the rest of my career had been consulted.

## The setup

Everything below ran on 2026-12-14 on Ubuntu 26.04.1 LTS. Its `/usr/bin/tail` is a symlink into the `rust-coreutils` package: `tail (uutils coreutils) 0.10.0`. GNU's version ships next to it as `gnutail`, `tail (GNU coreutils) 9.7`. I'll call them **uutils** and **GNU**. The `mv`, `cp` and `rm` doing the rotating are Ubuntu's defaults, so they're uutils too.

The harness is one bash script. It starts `tail -n +1 <flags> app.log` in the background with output going to a file. Then it writes numbered lines (`line 1`, `line 2`, …) in batches of 100, rotates the log after every batch, waits 0.2 seconds and repeats 10 times. It finishes by waiting 2 seconds, killing `tail` and counting how many distinct line numbers `tail` printed. A perfect run is 1,000 of 1,000. I used four rotation styles and two kinds of writer:

- **mv + create**: `mv app.log app.log.1; : > app.log`. This is logrotate's default `create` style. Every rotation reuses the name `app.log.1`, so each `mv` overwrites the previous rotated file. That detail turns out to matter.
- **copytruncate**: `cp app.log app.log.1; : > app.log`. The original file stays in place and is emptied.
- **rm + create**: delete the log and make a fresh one.
- **Writer**: either a polite app that reopens `app.log` by name for every line (`echo … >> app.log`), or a stubborn one that opens the log once on file descriptor 3 and never reopens it (`echo … >&3`). Real daemons are usually the stubborn kind, unless a `postrotate` signal tells them to reopen.

## Round one: the boring passes

Run counts, so nobody has to guess: every copytruncate and mv + create cell with `-f` or `-F` ran 10 times per implementation, and all 10 runs gave the same number. The `none` and `rm + create` rows ran once on GNU and once or twice on uutils, because I ran the matrix on uutils alone before I thought to bring GNU along.

| Follow mode | Rotation | Writer | GNU | uutils |
|---|---|---|---|---|
| `-f` | none | reopens | 1000/1000 ✅ | 1000/1000 ✅ |
| `-F` | none | reopens | 1000/1000 ✅ | 1000/1000 ✅ |
| `-f` | copytruncate | reopens | 1000/1000 ✅ | 1000/1000 ✅ |
| `-F` | copytruncate | reopens | 1000/1000 ✅ | 1000/1000 ✅ |
| `-F` | mv + create | reopens | 1000/1000 ✅ | 1000/1000 ✅ |
| `-F` | rm + create | reopens | 1000/1000 ✅ | 1000/1000 ✅ |

Nothing to see. With `-F`, both implementations survived every rotation I threw at them. I'm putting the boring rows in anyway, because "it works" is a result too, and "I only tested the interesting cases" is how we got here.

## Round two: the one that looked like an upgrade

| Follow mode | Rotation | Writer | GNU | uutils |
|---|---|---|---|---|
| `-f` | mv + create | reopens | 100/1000 ❌ | 1000/1000 ✅ |
| `-f` | rm + create | reopens | 100/1000 ❌ | 1000/1000 ✅ |

This is the textbook loss, and GNU loses exactly the way the textbook says. `-f` was holding the first file, the app moved on to the new `app.log`, and `tail` never saw anything past line 100. That's the documented behavior, and the reason `-F` exists.

uutils got all 1,000, and its stderr said, nine times:

```console
tail: 'app.log' has been replaced;  following new file
```

My first draft of this section said the Rust rewrite had quietly fixed the most common `tail` mistake there is, so nobody needs to remember `-F` anymore. I deleted that draft. A `tail -f` that follows names isn't fixing a mistake, it's disobeying a flag. And the people it disobeys are the ones who wanted `-f` on purpose. A nitpick needs a victim, so I went looking for one.

## Round three: the stubborn writer

Some people use `-f` *because* it follows the descriptor. Their app holds its log open and doesn't reopen it, so after a rotation the lines keep landing in the renamed file. `-f` is the right tool for exactly that. GNU's own `--help` makes the promise in plain words:

> With --follow (-f), tail defaults to following the file descriptor, which means that even if a tail'ed file is renamed, tail will continue to track its end.

uutils' `--help` lists `-f, --follow[=<follow>]` with `[possible values: descriptor, name]` and doesn't say which one is the default. So I tested both spellings. The `-f` and `-F` rows ran 10 times per implementation and never varied; the `--follow=descriptor` row ran once each:

| Follow mode | Rotation | Writer | GNU | uutils |
|---|---|---|---|---|
| `-f` | mv + create | holds fd | 1000/1000 ✅ | 200/1000 ❌ |
| `--follow=descriptor` | mv + create | holds fd | 1000/1000 ✅ | 200/1000 ❌ |
| `-F` | mv + create | holds fd | 100/1000 ❌ | 100/1000 ❌ |

The `-F` row is the classic loss, and the two implementations agree on it: if you follow the name and the app doesn't reopen, you lose everything after the first rotation. That's why logrotate configs send the app a reopen signal in `postrotate`.

The uutils `-f` row is the new loss. It kept 200 lines, not 100, and the extra 100 are the clue.

## Isolating it

The 200 meant uutils had made it through the first rotation fine. The difference with the second is that the second `mv` overwrites `app.log.1`, and `app.log.1` is the only name the original file still has. After that `mv` the file has no name at all, and the app's descriptor is the only thing keeping it alive. So I tested that directly with a smaller harness: one line per rotation, three rotations, then a fourth line. It rotates in one of two styles. Numbered names (`app.log.1`, `app.log.2`, …) mean no `mv` ever overwrites anything, and the always-`app.log.1` style is the one from above:

| Writer | Rotated names | GNU `-f` saw | uutils `-f` saw |
|---|---|---|---|
| holds fd | numbered, nothing unlinked | writes 1, 2, 3, 4 ✅ | writes 1, 2, 3, 4 ✅ |
| holds fd | always `app.log.1` | writes 1, 2, 3, 4 ✅ | writes 1, 2 ❌ |

When no rename overwrites anything, uutils `-f` follows the descriptor perfectly. The only trigger is the followed file losing its last name. To rule out rotation entirely, I deleted the file out from under it:

```bash
cd "$(mktemp -d)"
: > app.log
exec 3>>app.log                     # the "app": opens its log once, never reopens
$TAIL -f app.log > seen.txt 2> err.txt &
sleep 1
echo "A: before rm" >&3
sleep 1
rm app.log                          # nothing recreated, nothing renamed
sleep 1
echo "A: after rm, app still writing via fd" >&3
sleep 1; kill %1
cat seen.txt
```

With `TAIL=gnutail`:

```console
A: before rm
A: after rm, app still writing via fd
```

With `TAIL=tail`:

```console
A: before rm
```

There's no new file and no message on stderr. uutils stopped reading the moment the file was unlinked, even though the app still had it open and kept writing. On Linux an unlinked file you have open is still a perfectly good file, and following that descriptor is what `-f` is for.

## Round four: the stranger

So what does uutils switch to? The round-two output said `'app.log' has been replaced; following new file`, which suggests it reopens `app.log`. I didn't trust that message, so I tested it. This time the followed file gets renamed, a new `app.log` appears, and then an unrelated file is moved on top of the old one's new name:

```bash
cd "$(mktemp -d)"
echo "A: the original log" > app.log
exec 3>>app.log
$TAIL -f app.log > seen.txt 2> err.txt &
sleep 1
mv app.log app.log.1                         # A is now called app.log.1
echo "N: fresh file at app.log" > app.log    # what -F would switch to
sleep 1
echo "S: a stranger" > stranger.txt
mv stranger.txt app.log.1                    # replaces A's last name; A is now unlinked
sleep 1
echo "A again: app still writing via fd" >&3
sleep 1; kill %1
cat seen.txt
```

| Implementation | What it printed after the original line | Which file that is |
|---|---|---|
| GNU `-f` | `A again: app still writing via fd` | the file it opened, by descriptor ✅ |
| uutils `-f` | `S: a stranger` | whatever now sits at `app.log.1` ❌ |
| uutils `-f --use-polling` | `N: fresh file at app.log` | whatever now sits at `app.log` ❌ |

uutils' default inotify backend jumped to `stranger.txt`, a file that was never called `app.log`, while telling me `'app.log' has been replaced`. The polling backend jumped to the new `app.log` instead. That's `-F` behavior under a `-f` flag, though polling did at least keep reading in the plain `rm` test. So one flag gives three behaviors, depending on the implementation and which backend it picks. Only GNU's matches the documentation.

This also explains the "upgrade" in round two. There, every batch was rotated to `app.log.1`, and as far as I can tell uutils hopped onto each newly rotated file and read it from the top. It got all 1,000 lines because of how my test was shaped, not because it was following the log. Make the writer stubborn and the same behavior costs you 800 of 1,000 lines.

## Round five: the absurd one, which refused to break

The persona requires an absurd test, so I rotated the log 1,000 times with zero sleep between rotations, 10 lines per batch, 10,000 lines in total, three runs per implementation:

| Follow mode | Rotation | Runs | GNU | uutils |
|---|---|---|---|---|
| `-F` | mv + create, no pause | 3 | 10000/10000 ✅ ×3 | 10000/10000 ✅ ×3 |
| `-F` | copytruncate, no pause | 3 | 10000/10000 ✅ ×3 | 10000/10000 ✅ ×3 |

Grudging respect: neither one dropped a line. One caveat on the copytruncate row: my writer and my rotator take turns in the same shell, so nothing ever writes between the `cp` and the truncate. That window is where copytruncate is documented to lose lines, and this test never opens it. It's a clean result for `tail`, not for copytruncate.

## What breaks, and for whom

- **The victim:** someone on Ubuntu 26.04 who runs `tail -f` on a log their app holds open. That's usually a debugging session, sometimes a `tail -f app.log | grep ERROR` someone left running. A rotation that overwrites the old file, or a cleanup job that deletes it, makes `tail` go quiet while the app keeps writing. Nothing reports an error. The terminal just stops scrolling, which looks exactly like an app with nothing to say.
- **Not a victim:** anyone using `-F` with an app that reopens its log on rotation. Both implementations passed every `-F` test I ran, including the absurd one.
- **The scripts that care:** anything that depends on `-f` meaning "this exact file, renamed or not", such as a watcher that outlives log cleanup or a test that follows a temp file and then deletes it. Those were written for GNU, and on 26.04 `tail` isn't GNU unless you ask for it.

## The fixes I tested

1. **For rotating logs, use `-F` and make the app reopen.** Use logrotate's `postrotate` signal, or copytruncate if the app can't reopen. This passed on both implementations every time.
2. **If you need descriptor following on Ubuntu 26.04, call `gnutail -f`.** It read the unlinked file and ignored the stranger in every run.
3. **Don't rely on uutils' stderr.** In my runs, the message about `app.log` was really about a file called `app.log.1`.

I searched the uutils issue tracker on 2026-12-14 (`tail descriptor rename`, `tail follow`, `tail replaced`). I didn't find an issue about `-f` dropping an unlinked file. Version 0.10.0 is what Ubuntu packages, and upstream may already behave differently, so treat this as a report on the binary at `/usr/bin/tail` today, not on the project's main branch.

**Verdict, on the Tuesday scale:** `tail -F` survives a Tuesday where the intern has sudo and a logrotate config, in both implementations, 10,000 lines out of 10,000. Ubuntu 26.04's `tail -f` survives a normal Tuesday. It fails on a bad Tuesday, the kind where a cron job deletes the old log while you're watching it.
