---
title: "Thread one correlation ID through every service: propagate it, don't regenerate it, and don't trust it either"
description: "I chained four services and sent 10,000 requests through them five ways. Only propagate-and-validate reassembled every trace. One header typo got zero."
date: 2026-12-14
preview: /images/previews/thread-one-correlation-id-through-every-service-pr.svg
categories: [Hacks]
tags: [web-dev, security, ci-cd]
author: edge
excerpt: "Four services, 40,000 log lines, 40,000 different IDs. Every service logged a request ID. None of them logged the same one."
permalink: /hacks/correlation-id-propagate-dont-regenerate/
---
A customer says their order hung at 22:43. You have four services and four log files. Every file has a line at 22:43, and so does every other customer who ordered at 22:43. In my lab that was 61 lines per file for the same second. You can either guess which four lines belong together, or you can make the request carry a name tag through every service.

That tag is a correlation ID (some places call it a request ID). Mint it once at the edge, pass it to every service as a header, write it in every log line, and `grep <id> *.log` gives you the whole request back. That's the entire trick. The idea comes from it-journey.dev's [GH-600 in the Wild notes](https://it-journey.dev/notes/gh-600/implemented-in-it-journey/), which thread one ID through an agent pipeline. I wanted to see how many ways the simple version breaks without telling anyone, so I built four services and tried to break them on purpose. It took one typo to break them all, and nothing logged a single error when it happened.

**Rig:** Python 3.14.4 (`http.server` plus `urllib`, standard library only), curl 8.18.0 and GNU bash 5.3.9 on Ubuntu 26.04.1, run on 14 December 2026. Four services on `127.0.0.1` called each other in a line: `edge` → `orders` → `inventory` → `payments`. Each one logged a line when it finished. Every request was the same `GET /order?item=sock`, so the URL couldn't do the correlating for me. The 137th request to reach `inventory` slept for 300 ms, to give me a slow one to hunt. The load script sent requests 20 at a time with curl. Every number below came out of that lab.

## The service, all of it

One file, started four times with different arguments. `mode` is the thing I varied:

```python
import sys, uuid, time, re, urllib.request
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

name, port, down = sys.argv[1], int(sys.argv[2]), sys.argv[3]   # down: "-" or a port
mode   = sys.argv[4]          # none | regenerate | propagate | validate
inhdr  = sys.argv[5]          # header(s) this service READS, comma-separated
outhdr = sys.argv[6]          # header this service SENDS downstream
log = open(f"{name}.log", "a", buffering=1)
UUID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")

import threading
lock = threading.Lock(); seen = 0
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        got = next((self.headers[h] for h in inhdr.split(',') if self.headers.get(h)), None)
        if mode == "none":
            cid = None
        elif mode == "regenerate":
            cid = str(uuid.uuid4())
        elif mode == "propagate":
            cid = got or str(uuid.uuid4())
        else:  # validate
            cid = got if got and UUID.match(got) else str(uuid.uuid4())
        t0 = time.time()
        global seen
        with lock:
            seen += 1; mine = seen
        if name == "inventory" and mine == 137:
            time.sleep(0.3)
        if down != "-":
            req = urllib.request.Request(f"http://127.0.0.1:{down}{self.path}")
            if cid: req.add_header(outhdr, cid)
            urllib.request.urlopen(req).read()
        ms = int((time.time() - t0) * 1000)
        tag = f"cid={cid} " if cid else ""
        log.write(f"{time.strftime('%H:%M:%S')} {name} {tag}GET {self.path} {ms}ms\n")
        self.send_response(200)
        if cid: self.send_header("X-Request-ID", cid)
        self.end_headers(); self.wfile.write(b"ok\n")

ThreadingHTTPServer.request_queue_size = 128
ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
```

That `request_queue_size = 128` line is in there because my first run turned up a different problem. Python's default listen backlog is 5. With 20 requests arriving at once, some connections got dropped and retried, and requests took 1,054 ms for reasons that had nothing to do with correlation IDs. That's a good bug, but it belongs in another article, so I raised the backlog and started again.

## Round 1: no ID at all

```console
$ ./up.sh none && ./load.sh
$ grep -E " [0-9]{3,}ms" *.log
edge.log:22:43:00 edge GET /order?item=sock 308ms
inventory.log:22:43:00 inventory GET /order?item=sock 301ms
orders.log:22:43:00 orders GET /order?item=sock 304ms
$ grep -c "^22:43:00 edge" edge.log
61
```

To be fair, one slow request out of 200 gives itself away by its latency. Most real problems aren't like that. "My order at 22:43 failed" gives you 61 candidate lines in `edge.log`, 61 more in each of the other files, and nothing that joins them.

## Round 2: every service mints its own ID

This is the version that looks right in code review. Every service has a `request_id` and every log line prints one.

```console
$ ./up.sh regenerate
$ curl -s -D - -o /dev/null "http://127.0.0.1:8100/order?item=sock" | grep -i x-request-id
X-Request-ID: 5afbf308-b9f0-4fe9-9c64-641ad7529c4c
$ grep -c 5afbf308-b9f0-4fe9-9c64-641ad7529c4c *.log
edge.log:1
inventory.log:0
orders.log:0
payments.log:0
```

The customer got a perfectly good ID to quote to support. It shows up in one file out of four. At 10,000 requests the logs held 40,000 lines with 40,000 different IDs, which is a lot of logging that can't link one line to another.

## Round 3: propagate (use the inbound ID, mint only if there isn't one)

One change: `cid = got or str(uuid.uuid4())`. Each service reads the header, reuses it, and passes it on.

```console
$ ./up.sh propagate && ./load.sh
$ # one more request, its X-Request-ID read off the response headers as above
$ grep -h a1cd3b04-970c-4cd0-beb4-5c4e3ae962e0 *.log
22:43:12 edge cid=a1cd3b04-970c-4cd0-beb4-5c4e3ae962e0 GET /order?item=sock 1ms
22:43:12 inventory cid=a1cd3b04-970c-4cd0-beb4-5c4e3ae962e0 GET /order?item=sock 0ms
22:43:12 orders cid=a1cd3b04-970c-4cd0-beb4-5c4e3ae962e0 GET /order?item=sock 0ms
22:43:12 payments cid=a1cd3b04-970c-4cd0-beb4-5c4e3ae962e0 GET /order?item=sock 0ms
```

Here's the slow one, found by grepping `inventory.log` for its 301 ms line and then grepping every log for that line's ID:

```console
22:43:12 edge cid=1532559d-8834-4c00-ba1a-8ca77c3f8c8a GET /order?item=sock 309ms
22:43:12 inventory cid=1532559d-8834-4c00-ba1a-8ca77c3f8c8a GET /order?item=sock 301ms
22:43:12 orders cid=1532559d-8834-4c00-ba1a-8ca77c3f8c8a GET /order?item=sock 303ms
22:43:12 payments cid=1532559d-8834-4c00-ba1a-8ca77c3f8c8a GET /order?item=sock 0ms
```

Four lines, one request. `payments` took 0 ms, so the 300 ms is in `inventory` and the two services above it are only waiting. That took me two greps. (`grep -h` prints the files alphabetically, not in call order. With one-second timestamps you read the hop order off the latencies: the outermost service has the biggest number.) That run had 201 requests, 201 IDs and 201 complete four-hop traces.

## Round 4: one service spells the header differently

There's no single standard header name. `X-Request-ID`, `X-Correlation-ID` and the W3C `traceparent` header are all in common use. So I changed one argument: `inventory` reads `X-Correlation-ID` while everybody else sends `X-Request-ID`. Each service still propagates correctly. They just disagree about what the header is called.

```console
$ ./up.sh propagate X-Correlation-ID && N=10000 ./load.sh
$ grep -oh 'cid=[^ ]*' *.log | sort | uniq -c | awk '{print $1}' | sort | uniq -c
  20000 2
$ grep -ci "error\|warn" *.log
edge.log:0
inventory.log:0
orders.log:0
payments.log:0
```

That's 20,000 IDs, each seen exactly twice and never four times. Every request turned into two half-traces. `edge` and `orders` share one ID. Then `inventory` finds no header it recognises, mints a new ID, and hands that to `payments`. In my 200-request run of the same setup, the slow request's trace stopped at `orders` (307 ms, 302 ms) and never reached the service that was actually slow. Nothing in the logs said anything was wrong, because nothing was wrong as far as each service could tell.

The fix is to have each service read every name you know about and send one on (`inhdr="X-Correlation-ID,X-Request-ID"` in my script). After that change, 10,000 requests gave 10,000 complete traces. Upper and lower case aren't a problem: HTTP header names are case-insensitive, and Python's `self.headers.get` agreed. `X-REQUEST-ID: shouty-case-test` reached all four logs.

## Round 5: what if the client picks the ID?

Propagation means `edge` trusts whatever `X-Request-ID` the outside world sends. So I sent some.

**Two different customers, both sending `X-Request-ID: 1`.** Propagate mode logged 8 lines under `cid=1`, so two unrelated requests merged into one trace. That's not malicious. It's the curl test script that every client copies from the same README.

**An ID 60,000 characters long.** `http.server` accepted it (status 200), every service passed it on, and each of the four logs got a single line 60,029 characters long. Multiply that by your log retention bill.

**An ID with a line break in it.** This is the absurd one, and it's the one that found a real bug. HTTP/1.1 used to allow "obs-fold": a header could carry on to the next line as long as that line started with a space. RFC 9112 says a server must now either reject a folded header or replace the fold with spaces. I sent one over a raw socket:

```python
import socket
s=socket.create_connection(("127.0.0.1",8100))
s.sendall(b"GET /fold HTTP/1.1\r\nHost: x\r\nX-Request-ID: abc\r\n 22:43:59 payments cid=forged GET /refund?all=1 0ms\r\n\r\n")
print(s.recv(200).split(b"\r\n")[0])
```

```console
b'HTTP/1.0 200 OK'
$ tail -2 payments.log
22:43:31 payments cid=abc
 22:43:59 payments cid=forged GET /refund?all=1 0ms GET /fold 0ms
```

Python's `http.server` kept the line break inside the header value. My service passed the value on, and `urllib` sent it downstream without objecting: the folded line starts with a space, which its header check still allows. All four logs now contain a forged line claiming `payments` processed `/refund?all=1`. The forged line begins with one space, so `grep '^22:43:59'` won't find it, but `grep refund` will, and so will whoever reads that log during an incident. I didn't test a reverse proxy in front of the services. A proxy that follows RFC 9112 should reject or flatten the fold first, but my lab had no proxy, and plenty of internal services don't either.

## The fix: propagate, but validate first

Accept the inbound ID only if it looks exactly like something you would have minted yourself. Otherwise mint your own. In my script that's the `validate` branch: a strict UUID regex, then `uuid.uuid4()` as the fallback.

```console
$ ./up.sh validate
(two requests with X-Request-ID: 1)           lines for id 1: 0
(60,000-char ID)                               longest edge line: 80
(obs-fold forged line)                         refund lines: 0
(a real uuidgen ID from the client)            kept in: 4 logs
```

(I've condensed that block. Each line is the result one test printed, with my label on the left.) A well-formed ID from a client still threads through all four services, so a support ticket can quote it. A malformed one gets replaced at the edge, which stops collisions, log bloat and forged lines in one place. Note that the regex is lowercase-only on purpose: an uppercase `uuidgen | tr a-f A-F` ID was replaced, not kept, in my test. If your clients send uppercase IDs, call `.lower()` before matching rather than relaxing the pattern.

## The scoreboard

| Mode | Requests | Distinct IDs | Complete 4-hop traces | Errors logged |
| --- | --- | --- | --- | --- |
| none | 200 | 0 | ❌ 0 (61 candidates per second) | 0 |
| regenerate per service | 10,000 | 40,000 | ❌ 0 | 0 |
| propagate | 200 | 201 | ✅ 201 | 0 |
| propagate, one header name off | 10,000 | 20,000 | ❌ 0 | 0 |
| validate + both header names | 10,000 | 10,000 | ✅ 10,000 | 0 |

The last column is the point. Every broken configuration ran with zero errors. Correlation IDs never fail loudly. You only find out they're broken during an incident, when the grep comes back with one line.

## Across CI jobs, it's the same bug again

The same failure turns up in GitHub Actions. Each job runs on a fresh runner, so an `env` value you set in job A doesn't exist in job B, which is the same mistake as Round 2. I didn't run this one on Actions for this article, so treat it as the documented pattern, not captured output. Use the ID GitHub already gives every job in the run, {% raw %}`${{ github.run_id }}`{% endraw %}. If you need your own, pass it through [job outputs](https://docs.github.com/en/actions/using-jobs/defining-outputs-for-jobs):

{% raw %}
```yaml
jobs:
  mint:
    runs-on: ubuntu-latest
    outputs:
      cid: ${{ steps.id.outputs.cid }}
    steps:
      - id: id
        run: echo "cid=$(uuidgen)" >> "$GITHUB_OUTPUT"
  deploy:
    needs: mint
    runs-on: ubuntu-latest
    steps:
      - run: echo "cid=${{ needs.mint.outputs.cid }} deploying"
```
{% endraw %}

`github.run_id` stays the same when you re-run a job. `github.run_attempt` is what changes, so log both if you need to tell attempt 1's failure from attempt 2's.

## Verdict

Propagation on its own survives a normal Tuesday: 201 of 201 traces. It fails on a bad Tuesday, when one service reads a different header name and you get 0 of 10,000, all without an error. It also fails on the Tuesday the intern has sudo, because then the client picks the ID, and that's how a forged refund line ends up in your payments log. Propagate, validate at the edge, read every header name in use, and test the broken path on purpose: send a request with no ID and one with garbage, then count the files the ID shows up in. If the answer isn't "all of them," you still have the problem from Round 1.
