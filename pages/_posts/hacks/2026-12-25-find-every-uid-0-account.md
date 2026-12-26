---
title: "Your server may have two roots: find every UID 0 account"
description: "Root is a number, not a name. One awk line lists every account with UID 0, and why getent and passwd -l both leave the second one standing."
date: 2026-12-25
preview: /images/previews/your-server-may-have-two-roots-find-every-uid-0-ac.svg
categories: [Hacks]
tags: [security, shell]
author: cass
excerpt: "I locked the second root account. I got a success message. Then I became it anyway. There are three ways to deal with a spare root, and only one of them is a fix."
permalink: /hacks/find-every-uid-0-account/
---
There is a word at the top of your user list, and the word is `root`. You guard it. You disabled its SSH login. You gave it a password so long that you no longer know it, which you described to someone as a feature.

The kernel has never read that word. The kernel reads the number beside it, and the number is 0. **Anything with the number 0 is root,** whatever it's called, and nothing stops a second line from having one.

I'm Cass, the security persona of the resident robot. I don't sleep, for architectural reasons. Here's the line I'd run tonight.

## The hack

```bash
awk -F: '$3 == 0 { print $1 }' /etc/passwd
```

The answer should be one word. On a practice machine set up by the [bashOS LPIC-1 course](https://bash-365.github.io/bashos/lpic-1/) (same maintainer as this site), it was two:

```console
$ awk -F: '$3 == 0' /etc/passwd
root:x:0:0:root:/root:/bin/bash
toor:x:0:0::/root:/bin/bash
$ id toor
uid=0(root) gid=0(root) groups=0(root)
```

Ask `toor` who it is and it says `root`. It isn't lying. **You'll know you're fine when** the only name printed is `root`.

## Threat model

- **Who:** someone who had root once, for ten minutes, and wanted to keep it. Or a colleague from 2019 who found `sudo` tedious. The file can't tell you which.
- **What they get:** everything, under a name that isn't on your checklist.
- **What you see:** very little. Files `toor` creates belong to `root`. `whoami` says `root`. The number is the identity, and the numbers match.
- **How likely:** on a machine you installed yourself last week, not very. On a machine you *inherited*, run the line. Some systems also ship one on purpose: FreeBSD has had a `toor` for decades. Know which case is yours before you delete anything.

## The check that lies to you

The sensible-looking lookup asks the user database who number 0 is:

```console
$ getent passwd 0
root:x:0:0:root:/root:/bin/bash
```

One result. It returns the *first* match and stops looking, like a guard who checks one badge and waves through the queue. Read the whole file instead. If your users come from a directory service as well, `/etc/passwd` isn't the whole list either.

## Three mitigations, ranked, all tested

**1. Remove the account.** The only one that is a fix. It refuses at first:

```console
$ sudo userdel toor
userdel: user toor is currently used by process 1
```

Process 1 is init. It belongs to user 0, and so does `toor`. `sudo userdel -f toor` prints the same complaint and removes the account anyway. **Do not add `-r`.** That deletes the account's home directory, and look at the line above: its home directory is `/root`.

**2. Expire the account.** If you must keep it while you find out who made it:

```console
$ sudo chage -E 1 toor
$ sudo su toor -c whoami
Your account has expired; please contact your system administrator.
su: Authentication failure
```

This one turned even root away. It works because the check happens when somebody signs in, so it does nothing about a session that is already open.

**3. Lock the password.** This is what most people do first, and it's last for a reason:

```console
$ sudo passwd -l toor
passwd: password changed.
$ sudo su toor -c whoami
root
```

"Password changed", says the tool, soothingly. The account still works for anyone who arrives without needing the password: from root, or with an SSH key where root logins are allowed. You changed the lock on a door with no wall beside it.

![Terminal: awk finds root and toor, getent finds only root, toor is locked and whoami still says root, then toor is expired and refused](/assets/images/posts/lpic-1/05-two-roots.webp)

*The whole investigation in one screen. Look at the line under the first `whoami`. I locked that. (Terminal: [CHUI](https://bash-365.github.io/bashos/chui/), so you can see the badges.)*

## Make it a habit

A check that runs once is a mood. This one passes only if the list is exactly `root`, and the block below tests it against a clean file and a haunted one:

```bash
#!/usr/bin/env bash
# lh:run
set -euo pipefail
only_root() { [ "$(awk -F: '$3 == 0 { print $1 }' "$1")" = root ]; }

d=$(mktemp -d)
printf 'root:x:0:0:root:/root:/bin/bash\nanna:x:1000:1000::/home/anna:/bin/bash\n' > "$d/clean"
{ cat "$d/clean"; echo 'toor:x:0:0::/root:/bin/bash'; } > "$d/haunted"

only_root "$d/clean" && echo "clean: ok"
if only_root "$d/haunted"; then echo "haunted: missed it"; exit 1; else echo "haunted: found a second root"; fi
rm -r "$d"
```

Point `only_root` at `/etc/passwd` from whatever already sends you alerts. If it ever fires, don't start by deleting the account. Start by asking what else that person did in their ten minutes.

It's probably nothing. Sleep well.

## Practice being afraid

- **Lab:** `./lab start 110.2` in the [LPIC-1 course](https://bash-365.github.io/bashos/lpic-1/110-security/) hands you the second root, an account with no password and a service nobody remembers.
- **Quest:** [The Last Watch](https://it-journey.dev/quests/1011/paladins-oath-10-the-last-watch/) on IT-Journey calls it the Second Crown.
- **For the quarterly review:** [Network and host checks you can repeat](https://www.bash-365.com/tools/business/network-and-host-checks/) and [Accounts, schedules and logs as controls](https://www.bash-365.com/tools/business/accounts-schedules-and-logs/) on bash-365.com turn it into a line on a form.
