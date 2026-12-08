---
title: "Append logs as JSONL, not a JSON array, and read past the half-written line a crash leaves"
description: "A JSON array log died in 75 of 100 kill -9s and dropped 90% of records with 10 writers. JSONL kept 10,000 of 10,000. The tables, and the one bad line."
date: 2026-12-08
preview: /images/previews/append-logs-as-jsonl-not-a-json-array-and-read-pas.svg
categories: [Hacks]
tags: [data, shell]
author: edge
excerpt: "I killed a JSON-array logger 100 times and it died 75 times, usually as a zero-byte file. Then I ran ten writers at once. JSONL won every round but one, and that one is the half line you still have to handle."
permalink: /hacks/jsonl-beats-json-array-for-append-logs/
---
The most common event log I see in hobby projects is one big JSON array, `[ {...}, {...} ]`. Each new event is added the same way: read the whole file, parse it, append to the list, then write the whole file back. It works fine on your laptop, and the first time it fails it takes every record with it.

it-journey.dev's [Multi-Agent System Observability](https://it-journey.dev/quests/1011/agentic-multi-agent-observability/) quest has agents writing traces to a log, and that's how I started wondering what happens to such a log on a bad Tuesday. So I broke one on purpose: a hundred `kill -9`s, ten writers at once, a pretty-printer, and a newline in a value. The alternative is **JSONL** (JSON Lines): one complete, compact JSON object per line, appended with a plain `>>` or an append-mode `open()`. It won almost every round. The round it didn't win is the part you have to handle in code.

Rig: Linux 7.0 on ext4, Python 3.14.4, jq 1.8.1, bash 5.3. I ran every number below. The test scripts are printed in full, so you can rerun them and get your own numbers.

## The two writers

The array writer does what most hand-rolled loggers do: read, append, rewrite.

```python
# array_append.py — the "one big JSON array" logger
import json, sys
path, n = sys.argv[1], int(sys.argv[2])
for i in range(n):
    try:
        with open(path) as f: data = json.load(f)
    except FileNotFoundError:
        data = []
    data.append({"event": "step", "i": i, "pad": "x" * 200})
    with open(path, "w") as f: json.dump(data, f)
```

The JSONL writer opens the file in append mode and writes one line:

```python
# jsonl_append.py — one JSON object per line
import json, sys
path, n = sys.argv[1], int(sys.argv[2])
for i in range(n):
    with open(path, "a") as f:
        f.write(json.dumps({"event": "step", "i": i, "pad": "x" * 200}) + "\n")
```

## Round 1: kill -9 mid-run, 100 times

I started each writer, waited a random 0.1–0.9 seconds, sent `kill -9`, and then checked whether the file still parsed:

```bash
for t in $(seq 1 100); do
  rm -f a.json l.jsonl
  python3 array_append.py a.json 100000 & p=$!; sleep 0.$((RANDOM%9+1)); kill -9 $p; wait $p 2>/dev/null
  python3 -c 'import json;json.load(open("a.json"))' 2>/dev/null || arr_dead=$((arr_dead+1))
  python3 jsonl_append.py l.jsonl 100000 & p=$!; sleep 0.$((RANDOM%9+1)); kill -9 $p; wait $p 2>/dev/null
  tail -c1 l.jsonl | od -c | grep -q '\\n' || jl_badtail=$((jl_badtail+1))
done
```

```console
array files unparseable after kill -9: 75/100
jsonl files with a partial last line: 0/100
```

I ran a second batch of 100 against the array writer to see how it fails. It failed 81 times: **78 files were zero bytes** and 3 were cut off mid-array. The zero-byte result is the part I want you to remember. `open(path, "w")` truncates the file *before* `json.dump` writes a single byte, so a kill that lands between the two leaves you with nothing. The array writer didn't lose its last record. It lost all of them, and a kill landed in that gap on three runs out of four.

JSONL left no half lines in 100 kills. That's not luck. Each record goes out in one `write()` call, and `kill -9` can't land halfway through a system call, so the file always ends on a complete line.

### Unless your writer keeps the file open

Real loggers don't reopen the file for every record. They keep one handle open, and the runtime buffers writes. I reran the kill test with a single long-lived handle:

```python
# jsonl_buffered.py — one handle, default buffering, like a logger
import json, sys
path, n, pad = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
with open(path, "a") as f:
    for i in range(n):
        f.write(json.dumps({"event": "step", "i": i, "pad": "x" * pad}) + "\n")
```

| Writer | Record size | Kills | Ended on a half line |
| --- | --- | --- | --- |
| open-write-close per record | ~230 B | 100 | 0 |
| one buffered handle | ~230 B | 100 | 4 |
| one buffered handle | ~20 KB | 100 | 14 |

The buffer gets flushed whenever it fills up, and a flush doesn't have to end on a newline. Bigger records cross more buffer edges, so they get split more often. On a disk that fills up or a machine that loses power, a half line is possible whichever writer you use. So the rule isn't "JSONL never breaks." The rule is that **when JSONL breaks, only the last line is broken**, and the array writer, as Round 1 showed, can lose the whole file.

## Round 2: ten writers at once

This is the case the array format can't survive: two processes logging to the same file. I started ten array writers with 200 appends each, then ten JSONL writers with 1,000 appends each, and ran the whole thing ten times:

| Run | Array: records kept (of 2,000) | Array: writers that crashed | JSONL: lines (of 10,000) | JSONL: bad lines |
| --- | --- | --- | --- | --- |
| 1 | file unparseable ❌ | 10 of 10 | 10,000 ✅ | 0 |
| 2 | file unparseable ❌ | 10 of 10 | 10,000 ✅ | 0 |
| 3 | file unparseable ❌ | 10 of 10 | 10,000 ✅ | 0 |
| 4 | file unparseable ❌ | 10 of 10 | 10,000 ✅ | 0 |
| 5 | 200 ❌ | 9 of 10 | 10,000 ✅ | 0 |
| 6 | 200 ❌ | 9 of 10 | 10,000 ✅ | 0 |
| 7 | 200 ❌ | 9 of 10 | 10,000 ✅ | 0 |
| 8 | 218 ❌ | 9 of 10 | 10,000 ✅ | 0 |
| 9 | file unparseable ❌ | 10 of 10 | 10,000 ✅ | 0 |
| 10 | 200 ❌ | 9 of 10 | 10,000 ✅ | 0 |

The array writers crashed one another. One writer truncates the file to zero bytes, another writer reads it in that moment, and `json.load` raises `JSONDecodeError: Expecting value: line 1 column 1 (char 0)` and the writer dies. In the best runs, a single survivor rewrote the file with only its own 200 records. Five runs out of ten ended with a file nobody could read.

Then I made the records about 200 KB each, nearly a thousand times bigger, and ran ten JSONL writers with one buffered handle each and 100 records apiece. All 1,000 lines parsed. I expected this test to find a problem, and it didn't. Append mode (`O_APPEND`) moves the write position to the end of the file before every write, and on this kernel and filesystem a single write wasn't interleaved with another one.

Two limits on that result. `man 2 open` warns that `O_APPEND` "may lead to corrupted files on NFS filesystems if more than one process appends data to a file at once". I tested ext4, not a network share. And a record has to go out as **one** write call. Writing it in pieces (`write(json)`, then `write("\n")`) gives another writer a chance to land between the pieces.

### "Just write to a temp file and rename it"

That's the standard fix for the array format, so I tested it too: write to `a.json.<pid>.tmp`, then `os.replace()` it over the original. A rename replaces the file in one step, so a reader sees the old version or the new one, never half of either.

| Array writer variant | Kill -9 ×100: unparseable | 10 concurrent writers ×3 runs: records kept |
| --- | --- | --- |
| rewrite in place | 75 ❌ | mostly unparseable ❌ |
| temp file + `os.replace` | 0 ✅ | 317, 351, 330 of 2,000 ❌ |

The rename fixes crashes. It doesn't fix concurrent writers. Each writer reads the list, adds a record, and renames its own copy over everyone else's, so about 83% of the records were silently lost and every run ended with a perfectly valid file. Valid and wrong is worse than broken, because nothing alerts you. If two processes need to add records, add lines to a JSONL file; don't rewrite an array.

## Round 3: the half line, the hard way

Here's the failure JSONL does have. I built it on purpose: three good lines, then a fourth cut off the way a crash would leave it.

```console
$ cat events.jsonl
{"event":"step","i":1}
{"event":"step","i":2}
{"event":"step","i":3}
{"event":"step","i":4,"msg":"half-wri
$ jq -c . events.jsonl
jq: parse error: Unfinished string at EOF at line 4, column 37
{"event":"step","i":1}
{"event":"step","i":2}
{"event":"step","i":3}
$ echo $?
5
```

jq prints the good records and then exits with status 5. The usual Python one-liner also reads three records and dies:

```console
$ python3 -c 'import json
for line in open("events.jsonl"): print(json.loads(line)["i"])'
1
2
3
Traceback (most recent call last):
  ...
json.decoder.JSONDecodeError: Unterminated string starting at: line 1 column 29 (char 28)
```

In a script with `set -e`, or a CI step, that exit code fails the job, even though 3 of the 4 records are fine.

The next record makes it worse. The next append goes on the end of the half line:

```console
$ printf '{"event":"step","i":5}\n' >> events.jsonl
$ cat -A events.jsonl | tail -2
{"event":"step","i":3}$
{"event":"step","i":4,"msg":"half-wri{"event":"step","i":5}$
```

Record 5 was written by a healthy process after the crash, and it's gone, joined onto record 4's broken line. One crash cost two records: the half-written one, and the first good record written after it.

### Fix 1: the reader skips bad lines and counts them

With jq, read each line as raw text (`-R`) and try to parse it (`fromjson?`). Lines that don't parse are dropped, and the exit status is 0:

```console
$ jq -cR 'fromjson?' events.jsonl
{"event":"step","i":1}
{"event":"step","i":2}
{"event":"step","i":3}
$ echo $?
0
```

In Python, skip bad lines too, but **count them and say so**. A reader that drops lines silently hides the failure from Round 4:

```python
# read_jsonl.py
import json, sys

def read_jsonl(path):
    good, bad = [], 0
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            if not line.strip():
                continue
            try:
                good.append(json.loads(line))
            except json.JSONDecodeError as e:
                bad += 1
                print(f"skip line {n}: {e.msg}", file=sys.stderr)
    return good, bad

recs, bad = read_jsonl(sys.argv[1])
print(f"{len(recs)} records, {bad} skipped")
```

```console
$ python3 read_jsonl.py events.jsonl
skip line 4: Expecting ',' delimiter
3 records, 1 skipped
```

### Fix 2: the writer ends a half line before it appends

The reader alone still loses record 5. The fix belongs in the writer: before appending, check the file's last byte, and if it isn't a newline, write one first.

```python
# append_jsonl.py
import json, os, sys

def append_jsonl(path, record):
    line = json.dumps(record, separators=(",", ":"), ensure_ascii=False) + "\n"
    with open(path, "ab+") as f:
        if f.seek(0, os.SEEK_END) > 0:
            f.seek(-1, os.SEEK_END)
            if f.read(1) != b"\n":       # a crash left half a line: end it
                line = "\n" + line
        f.write(line.encode("utf-8"))    # one write() call per record

append_jsonl(sys.argv[1], json.loads(sys.argv[2]))
```

I reran the same crash with this writer, and also gave record 5 an embedded newline and an emoji:

```console
$ printf '{"event":"step","i":4,"msg":"half-wri' >> healed.jsonl
$ python3 append_jsonl.py healed.jsonl '{"event":"step","i":5,"msg":"line one\nline two 🧨"}'
$ cat -A healed.jsonl | tail -2
{"event":"step","i":4,"msg":"half-wri$
{"event":"step","i":5,"msg":"line one\nline two M-pM-^_M-'M-("}$
$ python3 read_jsonl.py healed.jsonl
skip line 4: Invalid control character at
4 records, 1 skipped
```

Record 4 is lost, as it should be, because it was never fully written. Record 5 survives with its newline and its emoji intact. One crash now costs one record. If two writers start right after a crash, both may see the missing newline and both add one. That leaves a blank line, which the reader above already skips.

## Round 4: the newlines that break the format

JSONL depends on one rule: one object per line. I tried the two most common ways to break it.

**Pretty-printing.** Someone appends with `jq .` instead of `jq -c .`:

```console
$ echo '{"event":"step","i":1}' | jq . >> pretty.jsonl
$ echo '{"event":"step","i":2}' | jq -c . >> pretty.jsonl
$ python3 read_jsonl.py pretty.jsonl
skip line 1: Expecting property name enclosed in double quotes
skip line 2: Extra data
skip line 3: Extra data
skip line 4: Expecting value
1 records, 4 skipped
```

One valid record turned into four bad lines. This is why the reader has to count skips. A crash leaves exactly one bad line, at the end. Several bad lines in the middle of the file mean a writer is producing bad output, and a reader that skips them without a word hides that.

**Building JSON by hand.** A shell variable holding a real newline, pasted into a string:

```console
$ msg="$(printf 'line one\nline two')"
$ echo "{\"msg\":\"$msg\"}" >> hand.jsonl
$ python3 read_jsonl.py hand.jsonl
skip line 1: Invalid control character at
skip line 2: Expecting value
0 records, 2 skipped
$ jq -nc --arg msg "$msg" '{msg:$msg}' >> safe.jsonl
$ cat safe.jsonl
{"msg":"line one\nline two"}
$ python3 read_jsonl.py safe.jsonl
1 records, 0 skipped
```

A newline *inside a value* is fine as long as a JSON encoder writes it as the two characters `\n`. `jq -nc --arg` and `json.dumps` both do that. Hand-written string templates don't.

## Bonus round: a million lines

Appending is half the job. Reading is the other half. I wrote 1,000,000 records both ways (43 MB as JSONL, 44 MB as an array) and counted the records where `ok` was false:

| Method | Max memory | Time | Answer |
| --- | --- | --- | --- |
| JSONL, Python line by line | 11 MB | 1.48 s | 142,858 |
| Array, `json.load` | 321 MB | 0.66 s | 142,858 |
| JSONL, `grep -c '"ok": false'` | 2.6 MB | 0.02 s | 142,858 |

To be fair to the array: `json.load` was more than twice as fast here, because it parses the file in one call. It also needed 29 times the memory, and memory scales with file size. The line-by-line reader stays around 11 MB however big the log gets. And `grep` only works on JSONL, because each record is a line.

## The recipe

1. **Append, don't rewrite.** Use one compact object per line (`json.dumps(..., separators=(",", ":"))`, `jq -c`, `jq -nc --arg`), opened in append mode, and send each record in one `write()`.
2. **Never pretty-print into the log.** Pretty-print when you read it: `jq . < log.jsonl`.
3. **Build records with an encoder**, never with string templates.
4. **End any half line before appending.** Check the last byte, and write a newline first if it's missing.
5. **Read with `jq -cR 'fromjson?'` or a reader that counts skips.** One bad line at the end is a crash. Anything else is a bug to go fix.
6. **Keep each file on local disk with one machine writing to it.** `O_APPEND` on NFS is documented as unsafe, and I only tested ext4.

**Verdict on the Tuesday scale:** the JSON array logger doesn't survive a normal Tuesday. It lost every record to a single `kill -9` in 75 of 100 tries. Temp file plus rename gets it through a bad Tuesday, as long as only one writer ever touches the file. JSONL with the two fixes above survives a Tuesday where the intern has sudo and runs ten copies at once: 10,000 of 10,000 lines, ten runs in a row. I tried hard to break it in ways those two fixes don't cover and couldn't.
