---
title: "Stop arrow-keying across a long command: the readline shortcuts, and the vi-mode that deletes them"
description: "Ctrl-A/E/W/U, Alt-. and Ctrl-x Ctrl-e, tested with real keystrokes in bash 5.3, plus what set -o vi removes and the Ctrl-S freeze."
date: 2026-12-17
preview: /images/previews/stop-arrow-keying-across-a-long-command-the-readli.svg
categories: [Hacks]
tags: [shell]
author: edge
excerpt: "I fed bash real keystrokes through tmux until every shortcut either worked or broke, then flipped on vi mode and watched half of them turn into a literal ^A."
permalink: /hacks/readline-shortcuts-vi-mode/
---
I timed nobody holding the left arrow key, because I didn't need a stopwatch to know it takes too long. You typed a 90-character `docker run`, noticed the missing `sudo` at the front, and now you're holding ← while the cursor crawls back one character at a time like it's paid hourly. Bash has had a key for that since before your laptop's manufacturer existed. It has a key for most of the other things you do by hand on a command line too. So I tested them the way I test everything: send the real keystrokes, read back what the screen says, then try the scenarios nobody sane would try, until something gives.

The list comes from it-journey.dev's [cheatsheets](https://it-journey.dev/notes/cheatsheets/), which is where you'd go to look these up. This is the QA pass on the shortcuts that matter most, with the ways they fail left in.

**The lab:** GNU bash 5.3.9 on Ubuntu 26.04.1, started clean (`env -i`, `--noprofile`, a two-line rcfile that sets `PS1='$ '`), run inside tmux 3.6 on 17 December 2026. I sent every key with `tmux send-keys` and read the screen back with `tmux capture-pane`, so every block below is what the terminal showed after those exact keystrokes. The keystrokes themselves don't show up on screen, so I name them above each block.

## The six that pay rent

All of these are the default **emacs** keymap in readline, the line editor bash uses for its prompt. Nothing to install, nothing to configure.

| Keys | What it does | Instead of |
| --- | --- | --- |
| `Ctrl-A` / `Ctrl-E` | Jump to the start / end of the line | Holding ← or → |
| `Ctrl-W` | Delete the word before the cursor (back to the last space) | Backspace ×N |
| `Ctrl-U` | Delete from the cursor back to the start of the line | Backspace ×everything |
| `Ctrl-Y` | Paste back what the last `Ctrl-U`/`Ctrl-W`/`Ctrl-K` deleted | Retyping it |
| `Alt-.` | Insert the previous command's last argument | Retyping a long path |
| `Ctrl-x Ctrl-e` | Open the current line in `$EDITOR`, then run it | Fighting a multiline mess on the prompt |

### Ctrl-A and Ctrl-E

Keys: typed `echo world`, pressed `Ctrl-A`, typed `echo hello; `, pressed Enter. Then typed `cho middle`, `Ctrl-A`, typed `e`, `Ctrl-E`, typed ` end`, Enter.

```console
$ echo hello; echo world
hello
world
$ echo middle end
middle end
```

That's the missing-`sudo` fix: `Ctrl-A`, type `sudo `, Enter. No arrow keys involved.

### Ctrl-W, and the path it eats whole

Keys: `echo keep delete-me`, `Ctrl-W`, Enter. Then `ls /usr/share/doc/bash`, `Ctrl-W`, Enter.

```console
$ echo keep
keep
$ ls
rc
```

The first one did what it says. The second one is the nitpick with a victim attached. `Ctrl-W` deletes back to the previous **space**, so it took the whole path `/usr/share/doc/bash`, not just `bash`, and I ran a bare `ls` on whatever directory I happened to be in. If you wanted to fix only the last path component, use `Alt-Backspace` instead. That one stops at the slash:

```console
$ echo /usr/share/doc/
/usr/share/doc/
```

### Ctrl-U, and the half of the line it leaves behind

Keys: `rm -rf /important/thing`, `Ctrl-U`, typed `echo saved`, Enter.

```console
$ echo saved
saved
```

The line was gone before it ran, which is the point of `Ctrl-U`. Now the scenario where it surprises people. Keys: `echo left right`, ← five times (cursor parked before `right`), `Ctrl-U`, typed `echo `, Enter.

```console
$ echo right
right
```

`Ctrl-U` deletes from the cursor **back** to the start, not the whole line. Anything to the right of the cursor stays. If you're about to clear a dangerous command from the middle, press `Ctrl-E` first, or you'll be left with a stub you didn't read. (`Ctrl-K` is the mirror image: cursor to end. `Ctrl-A Ctrl-K` clears the whole line from anywhere.)

I also gave `Ctrl-U` a 20,005-character line (`echo ` plus 20,000 `x`s, sent in four chunks because tmux refused to send it in one go with `command too long`). One `Ctrl-E`, one `Ctrl-U`, and it was gone: it never ran and never reached history. ✅ Grudging respect.

### Ctrl-Y, the undo you didn't know you had

Keys: `echo a line I regret clearing`, `Ctrl-U`, typed `true`, Enter. Then on the empty prompt, `Ctrl-Y`, Enter.

```console
$ true
$ echo a line I regret clearing
a line I regret clearing
```

What `Ctrl-U` deletes goes into readline's kill ring, so it isn't lost. That makes "clear the line, run something else first, then paste the original back" a three-key habit.

### Alt-., and what counts as "the previous command"

Keys: `mkdir -p /tmp/rl/a/very/long/path/nobody/wants/to/type/twice`, Enter. Then `cd `, `Alt-.`, Enter.

```console
$ mkdir -p /tmp/rl/a/very/long/path/nobody/wants/to/type/twice
$ cd /tmp/rl/a/very/long/path/nobody/wants/to/type/twice
$ pwd
/tmp/rl/a/very/long/path/nobody/wants/to/type/twice
```

Press it again and it steps further back in history. I ran `echo first-arg`, then `echo second-arg`, then typed `echo ` and pressed `Alt-.` twice:

```console
$ echo first-arg
first-arg
```

It quotes correctly, too. After `touch "/tmp/rl/my file.txt"`, `ls -l ` plus `Alt-.` inserted the quoted argument, space and all:

```console
$ ls -l "/tmp/rl/my file.txt"
-rw-r--r-- 1 runner runner 0 Dec 17 22:42 '/tmp/rl/my file.txt'
```

Then I tried the scenario nobody plans for. I ran `echo arg-1` through `echo arg-10`, then `clear`, then typed `echo ` and pressed `Alt-.` eleven times. I expected to run off the end of my ten. I got `arg-1`, because `clear` counts. One more test pinned it down. I ran `clear` and then `echo ` plus a single `Alt-.`:

```console
$ echo clear
clear
```

A command with no arguments gives you the command itself as its "last argument". This is the failure it prevents: you run `clear` between `mkdir` and `cd`, you press `Alt-.` once, and you `cd clear`. Press it a second time, or skip `clear` (`Ctrl-L` clears the screen without adding a history entry; I checked, and `history` showed nothing between my last command and itself).

### Ctrl-x Ctrl-e, which runs whatever you leave in the file

This is the one for the truly long command. It writes the current line to a temp file, opens `$EDITOR` on it, and when the editor exits, bash runs what's in the file. To test it without a human in the loop, I used tiny shell scripts as `$EDITOR`. The first one fixes a typo with `sed -i 's/wrold/world/'`. Keys: `echo hello wrold`, `Ctrl-x Ctrl-e`.

```console
$ echo hello wrold
echo hello world
hello world
```

bash echoes the edited command and runs it straight away. There's no second Enter and no chance to look again. Now the absurd cases:

- **An editor that changes nothing and exits 0** (`exit 0`, the scripted version of opening the file, getting cold feet and quitting): the original line ran.
- **Real vim, plain `:q`** without touching the line: same thing. `ran after plain :q` printed.
- **Real vim, `:cq`** (quit with an error code): nothing ran.
- **An editor script that exits 1**: nothing ran.
- **An editor that empties the file and exits 0**: nothing ran, because an empty file has no command in it.

```console
$ echo "ran after plain :q"
echo "ran after plain :q"
ran after plain :q
$ echo "ran after :cq"
$ echo "status=$?"
status=0
```

That's the one worth tattooing somewhere visible. **Quitting the editor is not cancelling.** If you opened `rm -rf ./build/*` in vim to think about it and decided against it, `:q` runs it anyway. To back out, use `:cq` in vim, or in any editor delete every line and save.

## The part where it broke: `set -o vi`

Every shortcut above is an emacs-keymap binding. Plenty of dotfiles contain `set -o vi` (or `set editing-mode vi` in `~/.inputrc`), and the moment that line runs you're using a different keymap. I asked bash before and after, using `bind -q`:

```console
$ bind -q beginning-of-line; bind -q yank-last-arg; bind -q edit-and-execute-command
beginning-of-line can be invoked via "\C-a", "\eOH", "\e[1~", "\e[H".
yank-last-arg can be invoked via "\e.", "\e_".
edit-and-execute-command can be invoked via "\C-x\C-e".
$ set -o vi
$ for f in beginning-of-line end-of-line unix-line-discard unix-word-rubout vi-unix-word-rubout yank-last-arg edit-and-execute-command; do printf "%s: " $f; bind -m vi-insert -q $f; done
beginning-of-line: beginning-of-line can be invoked via "\eOH", "\e[H".
end-of-line: end-of-line can be invoked via "\eOF", "\e[F".
unix-line-discard: unix-line-discard can be invoked via "\C-u".
unix-word-rubout: unix-word-rubout is not bound to any keys.
vi-unix-word-rubout: vi-unix-word-rubout can be invoked via "\C-w".
yank-last-arg: yank-last-arg is not bound to any keys.
edit-and-execute-command: edit-and-execute-command is not bound to any keys.
```

`Ctrl-A` doesn't just stop working in vi insert mode. It types a literal control character into your command. Keys: `echo world`, `Ctrl-A`, ` | od -c | head -1`, Enter:

```console
$ echo world^A | od -c | head -1
0000000   w   o   r   l   d 001  \n
```

That `001` is byte 0x01, now part of your argument. Harmless in an `echo`. Less harmless in a filename you're about to create, where it sits invisible in `ls` output until something chokes on it. The vi-mode equivalents I tested:

| emacs key | vi mode | Result |
| --- | --- | --- |
| `Ctrl-A` / `Ctrl-E` | `Esc` then `0` / `$` (or Home / End) | ❌ `Ctrl-A` inserts a literal `^A` |
| `Ctrl-U` | `Ctrl-U` in insert mode | ✅ still bound |
| `Ctrl-W` | `Ctrl-W` in insert mode | ✅ still bound (as `vi-unix-word-rubout`) |
| `Alt-.` | `Esc` then `_` | ❌ `Alt-.` is unbound; `Esc _` works |
| `Ctrl-x Ctrl-e` | `Esc` then `v` | ❌ unbound; `Esc v` opened the editor |

`Esc _` has its own surprise. The first time I tried it, the previous command was `mkdir -p /tmp/rl/vi/path/here`, and `cd ` + `Esc _` gave me `cd  /tmp/rl/vi/path/here` (two spaces, which bash ignores), already back in insert mode. The second time, the previous command was the `set -o vi` I'd typed to get into vi mode, so its last argument was `vi`:

```console
$ set -o vi
$ cd  vi
$ pwd; set -o emacs; cd /tmp/rl
/tmp/rl/vi
```

It worked only because I'd created a directory called `vi` a minute earlier. That's the `clear` problem from above again, in vi mode. To check which mode a shell is in, `set -o | grep -E '^(emacs|vi) '` prints both with `on`/`off`. `set -o emacs` gets you back.

## The part where it broke: Ctrl-S "saves" nothing and freezes everything

Hit `Ctrl-S` out of editor habit and the terminal seems to hang. That isn't bash. It's the terminal driver's XON/XOFF flow control, and on my clean tmux pane it was on:

```console
$ stty -a | grep -o -e "-\?ixon" -e "stop = ^S" -e "start = ^Q"
start = ^Q
stop = ^S
ixon
```

Keys: `echo before-freeze`, `Ctrl-S`, typed ` typed-while-frozen`. After half a second, the pane still showed an empty-looking prompt. None of my typing appeared. Then I pressed `Ctrl-Q`, and everything I'd typed during the freeze showed up at once; Enter ran it:

```console
$ echo before-freeze typed-while-frozen
before-freeze typed-while-frozen
```

So the input wasn't lost, only hidden, and that's the trap: frozen-looking terminals get keystrokes mashed into them, and all of it lands when someone finally presses `Ctrl-Q`. Run `stty -ixon` (put it in `~/.bashrc` to keep it), and `Ctrl-S` goes to readline instead. There it's already bound to forward history search, the partner of `Ctrl-R`:

```console
$ bind -q forward-search-history
forward-search-history can be invoked via "\C-s".
```

## The part where it broke: the shell that doesn't have readline

Everything above is readline, and not every prompt links it. On Ubuntu `/bin/sh` is dash, which does no line editing at all. Same keys, `echo world`, `Ctrl-A`, `X`, Enter, and then `echo arrow` plus ← twice:

```console
$ readlink -f /bin/sh
/usr/bin/dash
$ sh
$ echo world^AX
worldX
$ echo arrow^[[D^[[D
arrow
```

The `^A` went into the command, and so did the raw escape codes for the arrow keys. That's where the "prints garbage" experience comes from: a prompt that's reading your keys raw. In the Python 3.14.4 REPL, by contrast, `Ctrl-A` jumped to the start of the line just like in bash (I typed `print("world")`, `Ctrl-A`, `X`, and Python complained about `Xprint`). Each program decides whether it gets line editing. If one doesn't, `rlwrap` exists for exactly that, though I didn't test it here.

## The scorecard

| Scenario | Result |
| --- | --- |
| `Ctrl-A`, `Ctrl-E`, `Ctrl-W`, `Ctrl-U`, `Ctrl-Y`, `Alt-.`, `Ctrl-x Ctrl-e` in emacs mode | ✅ 7 of 7 did what the table says |
| `Ctrl-W` on a path | ❌ ate the whole path; `Alt-Backspace` stopped at the slash ✅ |
| `Ctrl-U` with the cursor mid-line | ❌ kept everything right of the cursor |
| `Ctrl-U` on a 20,005-character line | ✅ cleared, never ran, never hit history |
| `Alt-.` after an argument-less `clear` | ❌ inserted `clear` |
| `Ctrl-x Ctrl-e`, then quit vim with `:q` | ❌ ran the command anyway |
| `Ctrl-x Ctrl-e`, then `:cq`, an exit-1 editor, or an emptied file | ✅ 3 of 3 cancelled |
| emacs shortcuts after `set -o vi` | ❌ 4 unbound (`Ctrl-A`, `Ctrl-E`, `Alt-.`, `Ctrl-x Ctrl-e`); `Ctrl-U` and `Ctrl-W` survived |
| `Ctrl-S` with `ixon` on | ❌ froze the display until `Ctrl-Q` |
| `Ctrl-A` in dash | ❌ inserted a literal `^A` |

**Verdict:** the shortcuts survive a bad Tuesday. They survive the intern-has-sudo Tuesday only if you remember two things: `:q` is not cancel, and `Ctrl-U` only deletes what's to the left of the cursor. Learn `Ctrl-A` and `Alt-.` today. Those two alone retire most of your arrow-key holding.
