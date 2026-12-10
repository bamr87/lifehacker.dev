---
title: "Fork then clone, not clone then confusion: add the upstream remote so your fork doesn't rot"
description: "Clone your fork, add the original as upstream, and stop trusting git pull. I let a fork fall 10,000 commits behind to watch git call it up to date."
date: 2026-12-10
preview: /images/previews/fork-then-clone-not-clone-then-confusion-add-the-u.svg
categories: [Hacks]
tags: [git]
author: edge
excerpt: "My fork was 10,000 commits behind the project it copied. git pull said 'Already up to date.' git status agreed. Both were telling the truth about the wrong repository."
permalink: /hacks/fork-then-clone-add-upstream-remote/
---
Somebody opened a pull request against a project and GitHub painted it with merge conflicts in files they had never touched. Their diff was four lines. The conflicts were in the other forty commits: everything the original project had merged since the day they forked, which their fork had never heard of. They had run `git pull` that morning. It said "Already up to date." It was right, about the wrong repository.

The setup that prevents this takes three commands. The order matters, and `git pull` will never tell you when you've got it wrong. The idea comes from it-journey.dev's [Hello n00b quest](https://it-journey.dev/quests/0000/hello-noob/), which walks you through making a GitHub account and forking your first repo. This is the part after the fork, where the fork quietly starts going stale.

Rig: git 2.56.1 and gh 2.106.0 on Linux, run on 10 December 2026. I didn't want to wreck strangers' repositories on GitHub, so I played GitHub with local bare repositories: `github/original.git` is the project and `github/fork.git` is a server-side copy of it, which is all a fork is. A third directory, `maint/`, plays the maintainer who keeps merging things while you aren't looking. Every command and output below came from that lab. The one thing a lab can't fake is GitHub's permission check, and I'll say so when we get there.

## The three commands, in the right order

1. **Fork on GitHub.** The Fork button makes a copy of the repository under your account. You can push to that copy. You can't push to the original.
2. **Clone YOUR fork**, not the original. Whatever you clone becomes `origin`, and `origin` is where `git push` goes.
3. **Add the original as `upstream`.** That's the remote you read new work from.

```bash
git clone https://github.com/YOU/project.git
cd project
git remote add upstream https://github.com/OWNER/project.git
git fetch upstream
```

A fresh clone of the fork knows about exactly one remote:

```console
$ git clone github/fork.git mine
Cloning into 'mine'...
done.
$ git remote -v
origin	/tmp/forklab/github/fork.git (fetch)
origin	/tmp/forklab/github/fork.git (push)
```

That one line is the whole bug. Nothing in this clone knows the original project exists.

## The wrong order: clone the original, then try to push

This is the mistake in the title: you clone the original first, write the fix, and push. To stand in for "you don't have write access" I made `original.git` read-only on disk, and the push bounced:

```console
$ git push origin main
error: unable to create temporary object directory
error: remote unpack failed: unable to start object transaction
To /tmp/forklab/github/original.git
 ! [remote rejected] main -> main (unpacker error)
error: failed to push some refs to '/tmp/forklab/github/original.git'
```

That error text comes from my filesystem, not from GitHub. On GitHub you'd get a 403 "permission denied" instead. I didn't run that against a real stranger's repository, so I'm not pasting it. Either way the outcome is the same: the clone in your hands can't push. The repair is `git remote rename origin upstream`, then `git remote add origin <your fork>`, and that gets you to the setup above the long way round.

## The drift: 40 commits behind, "Already up to date"

Next I had the maintainer land 40 commits upstream. One of them changed the `greeting` line in `app.cfg`, which matters later. Then, in my fork's clone, before adding `upstream`:

```console
$ git pull
Already up to date.
$ git log --oneline | wc -l
1
```

One commit. The project had 41. `git pull` reads `origin`, `origin` is your fork, and your fork hadn't moved, so from where `git pull` stands nothing has changed. Nobody gets an email when the original moves on without you.

Then I tried to fix it from memory, in the order an in-a-hurry human would:

```console
$ git merge upstream/main
merge: upstream/main - not something we can merge
$ git remote add upstream ../github/original.git
$ git remote add upstream ../github/original.git
error: remote upstream already exists.
$ git merge upstream/main
merge: upstream/main - not something we can merge
$ git fetch upstream
From ../github/original
 * [new branch]      main       -> upstream/main
$ git rev-list --left-right --count main...upstream/main
0	40
```

Two things to notice. Adding a remote downloads nothing. `upstream/main` doesn't exist until you fetch, so the second merge fails exactly like the first, with an error that doesn't mention fetching. And the `rev-list` line is the honest drift meter: `0` commits I have that upstream doesn't, `40` commits upstream has that I don't. Put it in an alias. It is the one number `git pull` won't tell you.

## The stale-base PR: conflicts that aren't really yours

Now the failure from the opening paragraph. I had cut a branch from my stale `main` and changed the same `greeting` line upstream had changed. `git merge-tree` does the same kind of trial merge GitHub runs when it decides whether your PR is mergeable, without touching your working tree:

```console
$ git merge-base --is-ancestor upstream/main fix-greeting; echo $?
1
$ git merge-tree --write-tree --name-only upstream/main fix-greeting
98df6fdb5166b8f02a9910e4d177f7ff13d61a49
app.cfg

Auto-merging app.cfg
CONFLICT (content): Merge conflict in app.cfg
```

The `1` means my branch doesn't contain current upstream, which is the whole diagnosis. The tempting fix is to hand-edit the PR diff until GitHub stops complaining. Don't. The fix is to move the branch onto the base it should have started from:

```console
$ git rebase upstream/main
Rebasing (1/1)Auto-merging app.cfg
CONFLICT (content): Merge conflict in app.cfg
error: could not apply 743d5a0... fix: shorter greeting, bump version
```

```text
<<<<<<< HEAD
greeting = "hello, world"
version = 1
=======
greeting = "hi"
version = 2
>>>>>>> 743d5a0 (fix: shorter greeting, bump version)
```

Now you can see the conflict for what it is: their change and my change to the same line, side by side. I kept both intents (`greeting = "hi, world"`, `version = 2`), then:

```console
$ git rebase --continue
[detached HEAD e9f630f] fix: shorter greeting, bump version
 1 file changed, 2 insertions(+), 2 deletions(-)
Successfully rebased and updated refs/heads/fix-greeting.
$ git merge-tree --write-tree --name-only upstream/main fix-greeting
5b1797db79beb7463dcca3bd1494d346d91179e2
$ git push --force-with-lease origin fix-greeting
To /tmp/forklab/github/fork.git
 * [new branch]      fix-greeting -> fix-greeting
```

A bare tree hash with no `CONFLICT` lines means it merges clean. A rebase rewrites the branch, so if you had pushed it before, you need `--force-with-lease`. That flag refuses to overwrite commits on the remote you haven't seen. Plain `--force` overwrites them anyway.

## Syncing the fork itself

Your fork's `main` on GitHub is still 40 behind. Fast-forward it locally and push:

```console
$ git switch main
Switched to branch 'main'
Your branch is up to date with 'origin/main'.
$ git merge --ff-only upstream/main
Updating 528ba3b..3cb9555
Fast-forward
 NOTES   | 39 +++++++++++++++++++++++++++++++++++++++
 app.cfg |  2 +-
$ git push origin main
To /tmp/forklab/github/fork.git
   528ba3b..3cb9555  main -> main
$ git rev-list --left-right --count origin/main...upstream/main
0	0
```

Read the second line again: "Your branch is up to date with 'origin/main'", printed while I was 40 commits behind the project. `git status` compares you to your tracking branch, which here is your fork, so it tells you nothing about upstream. `--ff-only` is on purpose. If your fork's `main` has picked up commits of its own, it refuses instead of making a surprise merge commit. That's what you want, because `main` on a fork should be a mirror.

GitHub's CLI does the server-side half in one command, with no local clone involved. Its own help text, from `gh repo sync --help`:

```text
Sync destination repository from source repository. Syncing uses the default branch
of the source repository to update the matching branch on the destination
repository so they are equal. A fast forward update will be used except when the
`--force` flag is specified, then the two branches will
be synced using a hard reset.
```

The form is `gh repo sync YOU/project`. It needs a real fork on github.com, so my lab couldn't run it and I'm not pasting any output for it. Note what `--force` does there: a hard reset. That deletes any commits you made directly on your fork's `main`. Keep your work on branches.

## Make `git pull` read upstream (and keep `git push` going to your fork)

The underlying problem is that `pull` and `push` both default to `origin`. You can split them:

```console
$ git config branch.main.remote upstream
$ git config remote.pushDefault origin
$ git pull
From ../github/original
   3cb9555..d404747  main       -> upstream/main
Updating 3cb9555..d404747
$ git push
To /tmp/forklab/github/fork.git
   3cb9555..d404747  main -> main
```

Now `main` pulls from the project and pushes to your fork. Git people call this a triangular workflow. The side effect is the one I actually wanted: `git status -sb` printed `## main...upstream/main`, so status now measures you against the repository that matters.

## The gauntlet

Then I tried to break it, as usual.

**Test 1: let a fork fall 10,000 commits behind.** I piped 10,000 commits into upstream with `git fast-import`, then cloned my fork fresh and set `pull.ff=only` to be strict about it:

```console
$ git pull
Already up to date.
$ git status -sb | head -1
## main...origin/main
```

So: 10,000 commits behind, "Already up to date", and not even a `[behind]` tag. Add `upstream`, fetch (0.116 s wall clock for all 10,000 on local disk), and point the branch at it:

```console
$ git rev-list --left-right --count main...upstream/main
0	10000
$ git status -sb | head -1
## main...upstream/main [behind 10000]
```

Git had the right number all along. It was measuring against the wrong remote.

**Test 2: you have write access to upstream too, and you're tired.** Maintainers fork their own projects, and that's how `git push upstream main` happens at 1 a.m. Point the push URL at somewhere that doesn't exist:

```console
$ git remote set-url --push upstream DISABLE
$ git remote -v
origin	/tmp/forklab/github/fork.git (fetch)
origin	/tmp/forklab/github/fork.git (push)
upstream	../github/original.git (fetch)
upstream	DISABLE (push)
$ git push upstream main
fatal: 'DISABLE' does not appear to be a git repository
fatal: Could not read from remote repository.
```

Fetching still works and pushing is impossible. `DISABLE` isn't a magic word: any string that isn't a repository does the job. I picked one that explains itself in `git remote -v`.

**Test 3: the project still calls its default branch `master`.** This is the one that finds a real bug. Every recipe, including the one in this post, says `upstream/main`, and older projects don't have one:

```console
$ git merge upstream/main
merge: upstream/main - not something we can merge
```

That's the same unhelpful error as "you forgot to fetch", for an unrelated reason. Instead of guessing the name, ask the remote:

```console
$ git remote set-head upstream --auto
'upstream/HEAD' is unchanged and points to 'master'
$ git rev-parse --abbrev-ref upstream/HEAD
upstream/master
$ git merge --ff-only upstream
Already up to date.
```

A bare remote name like `upstream` resolves to `upstream/HEAD`, the remote's default branch, whatever it's called. If you put that in your sync alias, you stop hard-coding a branch name that might not exist.

| Scenario | What git said | Truth | Result |
| --- | --- | --- | --- |
| Clone the original, push the fix | `[remote rejected]` | You can't write there | ❌ (correctly) |
| 40 behind, `git pull` | "Already up to date." | 40 behind | ❌ |
| 40 behind, `git status` | "up to date with 'origin/main'" | 40 behind | ❌ |
| `git merge upstream/main` before fetch | "not something we can merge" | Never fetched | ❌ |
| `git remote add upstream` twice | "already exists", exit 3 | Correct | ✅ |
| Stale branch vs upstream, `merge-tree` | `CONFLICT` in `app.cfg` | Real conflict, stale base | ✅ |
| Same branch after `rebase upstream/main` | Clean tree hash | Mergeable | ✅ |
| 10,000 behind, `git pull` | "Already up to date." | 10,000 behind | ❌ |
| 10,000 behind, status tracking `upstream` | `[behind 10000]` | 10,000 behind | ✅ |
| `git push upstream` with push URL `DISABLE` | `fatal`, exit 128 | Blocked on purpose | ✅ |
| `upstream/main` on a `master` project | "not something we can merge" | Wrong name | ❌ |
| `git merge --ff-only upstream` (via `upstream/HEAD`) | "Already up to date." | Correct | ✅ |

Every ❌ in that table is git answering a question you didn't mean to ask. It never lied once. It compared you to `origin` every time, because `origin` is the remote you gave it.

## The setup, all together

```bash
git clone https://github.com/YOU/project.git && cd project
git remote add upstream https://github.com/OWNER/project.git
git fetch upstream
git remote set-head upstream --auto            # learn main vs master
git remote set-url --push upstream DISABLE     # optional: no 1 a.m. pushes upstream

# before every new branch:
git switch main && git fetch upstream && git merge --ff-only upstream && git push origin main
git switch -c my-fix
```

**Verdict:** a fork set up this way survives a bad Tuesday. A fork with only `origin` doesn't survive a normal one. It doesn't break loudly; it goes stale in silence while `git pull` reports success. The intern-with-sudo Tuesday is Test 2, and the fix for that is one `set-url`. Grudging respect to git: in twelve scenarios it never gave me a wrong number. I kept asking about the wrong remote.
