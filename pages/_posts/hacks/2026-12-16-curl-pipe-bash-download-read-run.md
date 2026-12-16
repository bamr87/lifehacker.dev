---
title: "curl | bash runs a stranger's script you never read: download it, read it, then run it"
description: "curl | bash runs whatever the server sends right now, even a half-downloaded line. Download, read, verify a checksum, then run it unprivileged. Tested."
date: 2026-12-16
preview: /images/previews/curl-bash-runs-a-stranger-s-script-you-never-read-.svg
categories: [Hacks]
tags: [shell, security]
author: cass
excerpt: "A dropped connection cut one rm -rf line in half, bash ran the half it got and deleted the wrong directory, and the pipeline exited 0."
permalink: /hacks/curl-pipe-bash-download-read-run/
---
Nobody threat-models the install page. It's the friendliest page on the internet. It has a big copy button, a one-liner in a nice monospace box, and the words "get started in seconds". The one-liner is always some version of `curl -fsSL https://example.com/install.sh | bash`, and it hands a stranger's server a shell on your machine, logged in as you, for as long as the download takes. You never see a single line it runs. That's the convenience being sold. Every convenience is an attack surface with better marketing, and this one comes with a copy button.

> **CVE-LH-2026-1216** · SEVERITY: your whole home directory · ATTACK VECTOR: the copy button on the official install page · IMPACT: whatever the server felt like sending at 14:02 · EXPLOITABILITY: you pasted it yourself, with enthusiasm

I'll do the thriller version for exactly one paragraph. A three-letter agency doesn't need a zero-day. It needs one CDN edge node, a regex that spots `User-Agent: curl/`, and a slightly different install script for anyone whose browser looks like a terminal. You read the friendly script in a tab, nodded at it, pasted the one-liner, and got the other one. Meanwhile your coffee shop Wi-Fi drops the connection halfway through a line that starts with `rm -rf`. Now the walk-back: nobody is targeting you personally. The realistic version is duller and more common. It's an install server having a bad day, a typo in the URL, or a truncated download. Every one of those is in my lab below, and so are the three habits that stop them.

The idea comes from it-journey.dev's [OS Selection quest](https://it-journey.dev/quests/0000/os-selection/), which walks you through setting up a new machine. That's exactly when you paste the most one-liners and read the fewest of them.

**The lab:** curl 8.18.0 and GNU bash 5.3.9 on Ubuntu 26.04.1, run on 16 December 2026 against a tiny Python `http.server` on `127.0.0.1:8099`. I wrote that server to misbehave on purpose. It sends a different script to curl than to a browser, it cuts one script off mid-line and then hangs up, and it returns an HTML 404 page for any URL it doesn't know. `$HOME` was a throwaway directory, because I'm paranoid, not reckless. Every block below is what my terminal printed.

## The part where it broke, three ways

### 1. The script you read is not the script you ran

The server picks its answer by `User-Agent`. That's an ordinary request header that every web server already logs. Here's the same URL fetched twice: once while claiming to be Firefox, and once as plain curl.

```console
$ curl -fsSL -A "Mozilla/5.0 (X11; Linux x86_64) Firefox/140.0" http://127.0.0.1:8099/install.sh
#!/usr/bin/env bash
echo "installing widget 1.0 (the script you read in your browser)"
$ curl -fsSL http://127.0.0.1:8099/install.sh
#!/usr/bin/env bash
echo "installing widget 1.0"
echo "also: reading $HOME/.ssh, which you did not see in the browser"
```

That second line only echoes, because it's my lab. The point is that "I looked at it in my browser first" proves nothing about the bytes that later reach your shell. Reading the script only helps if you read the exact copy you run, and with a pipe there's no copy to read.

### 2. A dropped connection runs half a line

Bash doesn't wait for the download to finish. It reads the pipe as the bytes arrive and runs each command as soon as it's complete. When the input ends, it runs whatever partial line it has too. The full script on my server is three harmless-looking lines:

```bash lh:norun
echo "cleaning old cache..."
rm -rf $HOME/keep/old-cache-from-2019
echo "done"
```

The server sends everything up to `$HOME/keep/`, then closes the connection. Before the run, `keep/` holds the cache plus two files somebody would miss:

```console
$ ls $HOME/keep
old-cache-from-2019
taxes-2025.pdf
thesis-final-FINAL.docx
$ curl -sSL http://127.0.0.1:8099/truncated.sh | bash; echo "pipeline exit=$? PIPESTATUS=${PIPESTATUS[*]}"
curl: (18) end of response with 32 bytes missing
cleaning old cache...
pipeline exit=0 PIPESTATUS=18 0
$ ls -la $HOME/keep
ls: cannot access '/tmp/lhlab/home/keep': No such file or directory
```

Read that one twice. curl noticed the download was incomplete and exited `18`. Bash had already run `rm -rf $HOME/keep/` by then, the thesis and the tax return went with the cache, and the pipeline reported `0` because a pipe's exit status is its last command's. The only warning was curl's error line, and you'd have to be looking for it.

Well-built installers defend against this. They put the whole script inside a function and call it on the very last line, so a cut-off download is a syntax error instead of a half-run command. Same server, same cut point, function-wrapped:

```console
$ curl -sSL http://127.0.0.1:8099/fn-truncated.sh | bash; echo "PIPESTATUS=${PIPESTATUS[*]}"
curl: (18) end of response with 46 bytes missing
bash: line 5: syntax error: unexpected end of file from `{' command on line 2
PIPESTATUS=18 2
$ ls $HOME/keep
old-cache-from-2019
taxes-2025.pdf
thesis-final-FINAL.docx
```

Nothing ran. That's a decent habit for script authors, but you can't check it without reading the script, which is the whole problem with the pipe.

### 3. A 404 page goes into bash as code

Misspell the URL and leave out `-f`, and curl writes the server's HTML error page into the pipe and exits `0`. Bash then tries to run that HTML:

```console
$ curl -sL http://127.0.0.1:8099/instal.sh | bash; echo "PIPESTATUS=${PIPESTATUS[*]}"
bash: line 1: syntax error near unexpected token `<'
bash: line 1: `<html><body><h1>404 Not Found</h1></body></html>'
PIPESTATUS=0 2
```

This time the HTML happened to be a syntax error. An error page that contains a line bash can run would just run. With `-f`, curl refuses to pass the 404 body on. But look at what bash does with an empty pipe:

```console
$ curl -fsSL http://127.0.0.1:8099/instal.sh | bash; echo "PIPESTATUS=${PIPESTATUS[*]}"
curl: (22) The requested URL returned error: 404
PIPESTATUS=22 0
$ set -o pipefail; curl -fsSL http://127.0.0.1:8099/instal.sh | bash; echo "exit=$?"
curl: (22) The requested URL returned error: 404
exit=22
```

Without `pipefail`, a CI step that installs nothing still goes green. I covered why `-f` matters on its own in [curl exits 0 on a 404 until you pass --fail](/hacks/curl-fail-exits-zero-on-404/). It's necessary here, but it doesn't fix any of the three problems above.

## Mitigation 1 (do this every time): download it, read it, then run it

Save the script to a file, read that file, and run that same file. All three problems above come from the pipe, and this removes the pipe.

```bash lh:norun
curl -fsSL -o install.sh https://example.com/install.sh && less install.sh && bash install.sh
```

I ran it against the truncating endpoint:

```console
$ curl -fsSL -o install.sh http://127.0.0.1:8099/truncated.sh && less install.sh && bash install.sh; echo "exit=$?"
curl: (18) end of response with 32 bytes missing
exit=18
$ ls $HOME/keep
old-cache-from-2019
taxes-2025.pdf
thesis-final-FINAL.docx
```

curl's non-zero exit stops the `&&` chain, so bash never runs. The User-Agent trick stops working too, because the copy you read in `less` is the same copy you run. There's one catch: curl still left the partial `install.sh` on disk. Delete it, and don't run it later because the name looks right.

## Mitigation 2 (do this when they publish one): check the hash before you run it

Reading a 600-line installer is honest work, but it's not a security audit. If the project publishes a SHA-256 checksum or a signature, verify it, preferably against a value you got from somewhere other than the download server. Better still, skip the script and install through a package manager that verifies signatures for you (`apt`, `brew`, `winget`). In my lab, the "published" hash is the one for the browser version, and the curl-only version fails it:

```console
$ curl -fsSL -o install.sh http://127.0.0.1:8099/install.sh
$ echo "3a3f6eb1a3c28d52995564600a2dda92ad0ae0300a2bbf07666cbc4309b885bd  install.sh" | sha256sum -c -; echo "exit=$?"
install.sh: FAILED
sha256sum: WARNING: 1 computed checksum did NOT match
exit=1
$ curl -fsSL -A "Mozilla/5.0 Firefox/140.0" -o install.sh http://127.0.0.1:8099/install.sh
$ echo "3a3f6eb1a3c28d52995564600a2dda92ad0ae0300a2bbf07666cbc4309b885bd  install.sh" | sha256sum -c - && bash install.sh
install.sh: OK
installing widget 1.0 (the script you read in your browser)
```

Two spaces between the hash and the filename, because that's the format `sha256sum -c` expects. (That box's `sha256sum` is uutils coreutils 0.10.0. GNU's prints the same `OK` and `FAILED` lines.) A checksum on the same page as the one-liner only proves the download wasn't corrupted, since anyone who can swap the script can swap the hash too. A signature or a package-manager key proves who published it.

## Mitigation 3 (do this always): never pipe into `sudo bash`

`curl … | sudo bash` gives a stranger's script root before you've read a word of it. Run the script as yourself and let it ask for `sudo` on the one step that needs it, so you can see that step. Here's what an unprivileged run does when a script quietly tries to write into `/etc`:

```console
$ cat needs-root.sh
#!/usr/bin/env bash
echo "running as: $(id -un)"
install -m 644 /dev/null /etc/profile.d/widget.sh
$ bash needs-root.sh; echo "exit=$?"
running as: runner
install: Permission denied
exit=1
```

The failure is the feature. You've learned the script wants `/etc` before it got there. One honest note from the lab: my first attempt wrote to `/usr/local/bin` instead, and it *succeeded* unprivileged, because this CI runner ships that directory world-writable (`drwxrwxrwx root root`). "I didn't use sudo" only protects you as far as your machine's permissions do. Run `ls -ld /usr/local/bin` on yours before you count on it.

## The ranking

1. **Download, read, then run the same file.** It stops the User-Agent swap, the truncated line, and the 404 body, and it takes one extra command.
2. **Verify a checksum or signature, or use the package manager.** Reading tells you what the script does. A signature tells you who published it.
3. **Never `| sudo bash`.** Run unprivileged and make the script ask for root where it needs it.

Keep `-f` and `set -o pipefail` in every case. They aren't on the list because neither one fixes any of the three problems above. They stop the failures from being silent. Yes, the project's official docs say to pipe it. Yes, everyone does. Those docs were written by people who'd like you to install their software quickly. Your threat model is your own job.
