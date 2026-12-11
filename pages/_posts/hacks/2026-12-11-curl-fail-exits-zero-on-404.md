---
title: "curl said 200 and your script marched on: curl exits 0 on a 404 until you pass --fail"
description: "curl only fails on network errors, so a 404 page lands in your data file with exit 0. Add -f, set pipefail, and branch on %{http_code}. All tested."
date: 2026-12-11
preview: /images/previews/curl-said-200-and-your-script-marched-on-curl-exit.svg
categories: [Hacks]
tags: [shell, security]
author: cass
excerpt: "curl fetched a 404 page, saved it as data.json, exited 0 and let the deploy go ahead. It didn't fail at all. It did what it's built to do."
permalink: /hacks/curl-fail-exits-zero-on-404/
---
Nobody threat-models `curl`. It's the most trusted program on your machine. It has no UI to phish and no settings page to misconfigure, and it sits in every CI job, Dockerfile and install script you have ever copied from a README. It's also an insider. Ask it for `data.json`, and if the server answers "404 Not Found, here's a little HTML page about it," curl will write that HTML page into `data.json`, exit `0`, and let your script carry on deploying it.

> **CVE-LH-2026-0404** · SEVERITY: your Monday · ATTACK VECTOR: a URL somebody renamed on Friday · IMPACT: an HTML apology published as your product catalogue · EXPLOITABILITY: no attacker needed, which is the scary part

I'll do the thriller version for exactly one paragraph. Somewhere a three-letter agency has worked out that it doesn't have to breach your pipeline. It only has to delete one file from a CDN, and your own scripts will swap your config for a 404 page and report success to your dashboard. Your dashboard turns green. Your build badge turns green. The agency goes home early. Now the walk-back: nobody is doing that to you. Your own server does it, the first time somebody moves an endpoint. The fix is three habits, ranked below. Every one of them ran in my lab.

The idea comes from it-journey.dev's [API Fundamentals quest](https://it-journey.dev/quests/0111/api-fundamentals/), which teaches HTTP status codes from the client side. This piece is about the client that ignores them.

**The lab:** curl 8.18.0, GNU bash 5.3.9 and jq 1.8.1 on Ubuntu 26.04.1, with `/bin/sh` as dash. I ran these on 11 December 2026 against a tiny Python `http.server` on `127.0.0.1:8099`. It returns 200 for `/data.json`, a 301 for `/moved.json`, a 500 with a JSON error body for `/boom`, and a 404 HTML page for everything else. I ran every command below against it, and the output is what my terminal printed.

## The part where it broke: exit 0, file full of HTML

```console
$ curl -s -o out.json http://127.0.0.1:8099/thing.json; echo "exit=$?"
exit=0
$ cat out.json
<html><body><h1>404 Not Found</h1></body></html>
```

That isn't a bug. By default curl reports *transport* failures only: DNS failed, the connection was refused, TLS fell over. A 404 is the server answering perfectly well that it has nothing for you, and curl treats a perfectly good answer as a success. `set -e` doesn't help either, because nothing in the script failed:

```bash
#!/usr/bin/env bash
set -euo pipefail
curl -sS -o data.json "$1"
echo "fetched $(wc -c < data.json) bytes, deploying"
```

```console
$ bash fetch.sh http://127.0.0.1:8099/thing.json; echo "exit=$?"
fetched 49 bytes, deploying
exit=0
```

Forty-nine bytes of "Not Found," deployed with every strict-mode flag switched on. The damage turns up later and somewhere else. `jq` chokes on it with `jq: parse error: Invalid numeric literal at line 1, column 20`, and a config file you `source` turns into ``syntax error near unexpected token `<'``. Neither error says anything about a 404, so you lose an hour looking in the wrong place.

## Mitigation 1 (do this everywhere): `-f`, spelled `-fsS`

`-f` / `--fail` makes curl exit with code 22 on any HTTP status of 400 or above, and it doesn't write the error page:

```console
$ rm -f out.json; curl -s --fail -o out.json http://127.0.0.1:8099/thing.json; echo "exit=$?"
exit=22
$ ls out.json
ls: cannot access 'out.json': No such file or directory
```

Notice that with `-s` alone the failure is *silent*: exit 22 and not one word on the screen. Add `-S` (`--show-error`) so it prints a line on stderr while keeping the progress bar off:

```console
$ curl -sS --fail -o out.json http://127.0.0.1:8099/thing.json; echo "exit=$?"
curl: (22) The requested URL returned error: 404
exit=22
```

The same script with `curl -fsS` stops where it should:

```console
$ bash fetch.sh http://127.0.0.1:8099/thing.json; echo "exit=$?"
curl: (22) The requested URL returned error: 404
exit=22
```

**The convenience tax on `--fail`:** it throws away the error body, and that's often the most useful thing the server said. Against my 500 endpoint, plain `--fail` gives you the status code and nothing else:

```console
$ curl -sS --fail http://127.0.0.1:8099/boom; echo "exit=$?"
curl: (22) The requested URL returned error: 500
exit=22
```

`--fail-with-body` (curl 7.76.0 and later) still exits 22 but keeps the body, so the request id actually reaches your CI log:

```console
$ curl -sS --fail-with-body http://127.0.0.1:8099/boom; echo "exit=$?"
curl: (22) The requested URL returned error: 500
{"error": "database is on fire", "request_id": "abc123"}
exit=22
```

Use `--fail-with-body` when a person will read the log. Use `-f` with `-o` when a program will read the file, because there you want no file at all rather than an error page wearing a `.json` extension.

**The redirect trap:** curl doesn't follow redirects unless you pass `-L`, and a 3xx isn't an error, so `--fail` stays quiet:

```console
$ curl -sS --fail -o m.json http://127.0.0.1:8099/moved.json; echo "exit=$?"
exit=0
$ wc -c m.json
0 m.json
$ curl -sS --fail -L -o m.json http://127.0.0.1:8099/moved.json; echo "exit=$?"
exit=0
$ cat m.json
{"ok": true, "items": [1,2,3]}
```

Exit 0 and an empty file. That's arguably worse than the HTML page, because an empty file gets past more parsers. If you're downloading something, you almost always want `-fsSL`.

## Mitigation 2 (do this for every pipe): `set -o pipefail`

Here's the one that got me. `--fail` on its own does *not* protect `curl … | sh`. The classic install one-liner, pointed at a typo'd URL:

```console
$ curl -s http://127.0.0.1:8099/instal.sh | sh; echo "exit=$?"
sh: 1: Syntax error: redirection unexpected
exit=2
```

That's dash trying to run the 404 page as shell code. It failed here because `<html>` happens to be a syntax error. You're trusting the server's error page to be bad shell, and nothing guarantees that. Add `-f` and it gets *quieter*, not safer:

```console
$ curl -fsS http://127.0.0.1:8099/instal.sh | sh; echo "exit=$?"
curl: (22) The requested URL returned error: 404
exit=0
```

Exit **0**. curl failed properly, `sh` got empty input, ran nothing, and succeeded, and a pipeline's exit status is the status of its *last* command. Your installer "succeeded" at installing nothing. `set -o pipefail` makes the pipeline report the failure:

```console
$ bash -c 'set -o pipefail; curl -fsS http://127.0.0.1:8099/instal.sh | sh; echo "exit=$?"'
curl: (22) The requested URL returned error: 404
exit=22
```

The same applies to `curl | jq`, `curl | tar x` and `curl | tee`. If curl sits on the left of a pipe, you need both `-f` and `pipefail`. (Piping a stranger's script into a shell at all is its own threat model. Today we're only making sure the failures fail.)

## Mitigation 3 (do this for data you keep): download to a temp file, branch on the code, then move it into place

There's one more trap, and `--fail` causes it. When the request fails, curl leaves the *existing* file alone:

```console
$ echo '{"ok": true, "items": ["yesterday"]}' > out.json
$ curl -sS --fail -o out.json http://127.0.0.1:8099/thing.json; echo "exit=$?"
curl: (22) The requested URL returned error: 404
exit=22
$ cat out.json
{"ok": true, "items": ["yesterday"]}
```

If anything ignores that 22 (a `|| true`, a `continue-on-error`, a teammate's cron job), the next step reads yesterday's data and has no idea it's stale. When the data matters, ask curl for the status code with `-w '%{http_code}'`, download to a scratch file, and only replace the real file on a 2xx:

```bash
#!/usr/bin/env bash
set -uo pipefail
url=$1
code=$(curl -sS -o body.tmp -w '%{http_code}' "$url")
case $code in
  2??) mv body.tmp data.json; echo "ok ($code)";;
  404) echo "not there ($code), keeping old data.json" >&2; rm -f body.tmp;;
  *)   echo "server said $code:" >&2; cat body.tmp >&2; rm -f body.tmp; exit 1;;
esac
```

Against each kind of endpoint in the lab:

```console
$ bash branch.sh http://127.0.0.1:8099/data.json; echo "exit=$?"
ok (200)
exit=0
$ bash branch.sh http://127.0.0.1:8099/nope; echo "exit=$?"
not there (404), keeping old data.json
exit=0
$ bash branch.sh http://127.0.0.1:8099/boom; echo "exit=$?"
server said 500:
{"error": "database is on fire", "request_id": "abc123"}
exit=1
$ bash branch.sh http://127.0.0.1:8099/moved.json; echo "exit=$?"
server said 301:
exit=1
```

Every outcome is a decision *you* made: a 404 keeps the old data on purpose, a 500 fails loudly with the server's own explanation, and a redirect you didn't expect stops the run instead of leaving an empty file. A server that isn't there at all falls into the `*` branch too, because curl reports the code as `000`:

```console
$ code=$(curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:8098/); echo "code=$code exit=$?"
curl: (7) Failed to connect to 127.0.0.1 port 8098 after 0 ms: Could not connect to server
code=000 exit=7
```

Don't use this pattern as a drop-in for `-f`: `-w '%{http_code}'` without `-f` exits 0 on a 404, so the `case` is the only thing protecting you. Keep the `case` exhaustive, with a `*)` that exits non-zero. A `case` with no default is just `--fail` that fails open.

## The ranking

1. **`curl -fsSL`** in every script that downloads anything. It's five characters, and it turns "saved the error page" into exit 22.
2. **`set -o pipefail`** in any script where curl sits on the left of a pipe. Without it, `-f` fails into the void and `sh` reports success.
3. **Temp file, `%{http_code}`, `case`, then `mv`** for data you keep between runs, so a failure can never leave yesterday's file pretending to be today's.

**You'll know it worked when** pointing your script at a URL you just made up gives a non-zero exit and a `curl: (22) … 404` line in the log, instead of a green check mark next to `fetched 49 bytes, deploying`.
