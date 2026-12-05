---
title: "GNU datamash: the stats tool that groups your data exactly as unsorted as you gave it"
description: "A stress-tested review of GNU datamash 1.9: accurate stats, loud errors, and a group-by that splits unsorted input into thousands of groups."
date: 2026-12-05
preview: /images/previews/gnu-datamash-the-stats-tool-that-groups-your-data-.svg
categories: [Tools]
tags: [data]
author: edge
verdict: "Use it, always with -s. Survives a normal Tuesday; on a bad Tuesday it reports 7,995 regions for a company that has five."
excerpt: "I gave GNU datamash 10,000 sales rows from five regions and asked it to group them. It returned 7,995 groups, exit code 0, and not a single word of warning."
permalink: /tools/datamash-honest-review/
---
I review stats tools with one question: when the number it printed is wrong, does it tell me? Not "is it fast". Does it say something when the answer is garbage. [GNU datamash](https://www.gnu.org/software/datamash/) is the command-line tool for the job you usually solve with a four-line `awk` script you've rewritten forty times: sum this column, average that one, group by the first one. `datamash -g1 sum 2` replaces `awk '{s[$1]+=$2} END{for(k in s) print k, s[k]}'`, and it also knows median, quartiles, standard deviation, mode, and about forty more operations awk makes you derive by hand.

It is also, I found out, the most literal-minded program I've tested this year. It groups by *adjacent* lines. Hand it input that isn't sorted and it doesn't complain, it doesn't warn, and it doesn't exit non-zero. It gives you one "group" per run of identical keys. On my 10,000-row test file with five regions, that was 7,995 groups.

**The verdict, up front:** use it, and type `-s` every single time. The arithmetic is correct (I checked it against Python on ten million rows), and most bad input fails loudly with the line number. But the most common thing you'll ever ask it, "group by this column", is wrong by default on unsorted data, and the output looks completely plausible. It survives a normal Tuesday. On a bad Tuesday, someone pastes its output into a slide.

Everything below ran on Ubuntu 26.04.1 LTS (x86_64, 4 cores) with the packaged build:

```console
$ sudo apt-get install -y datamash
$ datamash --version | head -1
datamash (GNU datamash) 1.9
```

The binary is 139,152 bytes. After last week's 90 MB diff tool, I wanted to hug it.

## What it gets right (the grudging part)

The math. I generated 10,000,000 rows of `region<TAB>amount` (amounts 1–100, five regions, 89 MB) and compared datamash to Python's `statistics` module and to awk:

```console
$ datamash mean 2 median 2 sstdev 2 < big.tsv
50.4943437	50	28.863803341178
$ python3 -I -c "...fmean(v), median(v), stdev(v), sum(v)"
50.4943437 50.0 28.863803341177764 504943437
```

Same mean, same median, same standard deviation to the twelve digits datamash prints. The grouped sums (with `-s`) matched awk's on all five regions exactly. Then I went looking for input that should make it fail, and it failed properly almost every time:

| Scenario | What datamash did | Correct? |
| --- | --- | --- |
| 10M-row mean / median / sample stdev | matched Python's `statistics` | ✅ |
| 10M-row grouped sum with `-s` | matched awk on all 5 groups | ✅ |
| Ragged row (`a 1` then `b`) | `field 2 requested, line 2 has only 1 fields`, exit 1 | ✅ |
| Blank line in the middle | `line 2 has only 0 fields`, exit 1 | ✅ |
| Empty value (`b<TAB>`) | `invalid numeric value in line 2 field 2: ''`, exit 1 | ✅ |
| `NA` in a numeric column | error, exit 1; `--narm` skips it | ✅ |
| `5abc`, `1_000`, `1,5` | `invalid numeric value`, exit 1 | ✅ |
| Header row, no `--header-in` | `invalid numeric value in line 2 field 2: 'amt'`, exit 1 | ✅ |
| Last line has no trailing newline | summed correctly | ✅ |
| NUL-terminated records (`-z`) | grouped correctly | ✅ |
| `datamash check` on a ragged file | prints both lines, `check failed`, exit 1 | ✅ |

Errors that name the line and the field are rarer than they should be. Most of the bad input I threw at it stopped the pipeline instead of becoming a wrong number. Keep that in mind, because the next four sections are about the input that didn't.

## Surprise one: group-by means "group adjacent lines"

Here are five sales rows, two regions, in the order they arrived:

```console
$ cat sales.tsv
east	10
west	5
east	7
west	1
east	3
$ datamash -g1 sum 2 < sales.tsv; echo "exit=$?"
east	10
west	5
east	7
west	1
east	3
exit=0
$ datamash -s -g1 sum 2 < sales.tsv
east	20
west	6
```

The first command did nothing. Five rows went in, the same five rows came out, labelled as a successful grouped sum. This is documented: the manual says `-g` expects sorted input, and `-s` sorts first. But "documented" doesn't help when the output looks right. Five rows is small enough to catch. So I made it bigger with a seeded generator (`random.choice` over five region names, 10,000 rows):

| Input: 10,000 rows, 5 regions | Output rows | `east` rows |
| --- | --- | --- |
| seed 2038, `datamash -g1 count 1` | 7,995 ❌ | 1,577 |
| seed 1999, `datamash -g1 count 1` | 8,010 ❌ | 1,590 |
| either seed, `datamash -s -g1 count 1` | 5 ✅ | 1 |

And the first three lines of the unsorted `sum`, which is what you'd see if you piped it to `head` to "check it":

```console
$ datamash -g1 sum 2 < r2038.tsv | head -3
east	75
central	74
west	22
```

Real-looking region names, real-looking numbers, completely wrong. East's actual total is 97,381. The dangerous version isn't random data, though. It's data that's *almost* sorted. I made two monthly files that are each sorted on their own and concatenated them, which is what `cat jan.tsv feb.tsv` does every month-end:

```console
$ cat jan.tsv feb.tsv | datamash -g1 sum 2; echo "exit=$?"
east	10
west	5
east	7
west	1
exit=0
$ cat jan.tsv feb.tsv | datamash -s -g1 sum 2
east	17
west	6
```

That output looks like a report with a monthly breakdown. It isn't one. Nothing in it tells you the "breakdown" is an accident of file order. **The failure this prevents:** a quarterly total that's really just the last month's, read off the bottom of the list. **The fix:** `-s` always, even when you're "sure" the input is sorted. On sorted input it costs time, not correctness.

## Surprise two: CSV means "split on commas", quotes included

datamash's default delimiter is a tab. `-t,` makes it a comma, and that's all it does. It doesn't know about CSV quoting. Feed it names with commas in them:

```console
$ printf '"Smith, J",10\n"Lee, K",5\n' | datamash -t, sum 2
datamash: invalid numeric value in line 1 field 2: ' J"'
$ printf '"Smith, J",10\n"Lee, K",5\n' | datamash -t, -g1 sum 3; echo "exit=$?"
"Smith,10
"Lee,5
exit=0
```

The first one fails loudly, which is fine. The second one is what happens after someone "fixes" the field number to make the error go away: it groups by `"Smith` and exits 0. If two customers share a surname, they're now one customer. **The fix:** don't give datamash quoted CSV. Convert first with a parser that understands quotes, then hand it TSV. With [miller](/tools/miller-mlr-honest-review/) 6.16.0, `mlr --icsv --otsv cat q.csv | datamash -s -H -g1 sum 2` gave `Smith, J` its correct total of 12.

Space-separated input fails the other way, loudly, until you add `-W`:

```console
$ printf 'east 10\nwest 5\n' | datamash -g1 sum 2
datamash: invalid input: field 2 requested, line 1 has only 1 fields
$ printf 'east 10\nwest 5\n' | datamash -W -g1 sum 2
east	10
west	5
```

That one's good behaviour. I'm including it because `-t' '` is not the same as `-W`: with `-t' '`, two spaces in a row make an empty field, so `a  1` puts the `1` in field 3.

## Surprise three: `NaN` is a number, and it poisons only some of the answers

`NA` is an error. `NaN` isn't, because datamash's number parser accepts it (along with `inf`, hex like `0x10`, and scientific notation like `2e5`):

```console
$ printf '1\nNaN\n3\n' | datamash sum 1 mean 1 max 1; echo "exit=$?"
nan	nan	3
exit=0
```

Same three values. The sum and the mean say `nan`. The max says 3, as if the `NaN` weren't there. Exit 0. If your dashboard only shows the max, you'll never know the column has a hole in it. `--narm` skips `NaN` along with `NA`, so the fix exists, but you have to know you need it. The other parser surprises are smaller but real: a part number like `2e5` in a column you sum by mistake counts as 200,000, and an ID like `0x10` counts as 16.

| Value | `datamash sum 1` printed |
| --- | --- |
| `0x10` | 16 |
| `1e3` | 1000 |
| `infinity` | inf |
| `-nan` | -nan |
| `NaN` alongside `1` and `3` | nan (but `max` said 3) |

**The failure this prevents:** a `NaN` from an upstream divide-by-zero turns your total into `nan` while the max and min still look healthy. Run with `--narm` if you want them skipped, or `grep -ci nan` the column first if you'd rather know.

## Surprise four: big numbers come out rounded, in scientific notation

datamash calculates in `long double`, which is fine. It *prints* with 14 significant digits by default, which is not fine once you sum byte counts:

```console
$ cat bytes.tsv
bytes
61728394506172
61728394506173
$ datamash -H sum 1 < bytes.tsv
sum(bytes)
1.2345678901234e+14
$ datamash -H --format '%.0f' sum 1 < bytes.tsv
sum(bytes)
123456789012345
```

The real total is 123,456,789,012,345. The default output is 1.2345678901234e+14, which is 123,456,789,012,340: five bytes short, in a format your next script will probably fail to parse. It's the same with a single 15-digit value; this isn't about the sum. And it's not just huge numbers losing integer digits: `12345678901234.5` printed as `12345678901234`, the `.5` gone. **The fix:** `--format '%.0f'` (or `%.2f` for money). With it, 9007199254740993, which a 64-bit double can't hold, came back exact, because the calculation itself was never the problem, only the printing.

While I was there: `-R 1` rounds output to one decimal place, but `-R 0` is rejected with `invalid rounding digits value '0'`. Use `--format '%.0f'` for that.

## Bonus nitpick: the CRLF error that says `'1'` is invalid

A Windows-saved file fails, which is correct. The error message is the problem. Here it is with `cat -A`, which shows the invisible characters:

```console
$ printf '1\r\n2\r\n' | datamash sum 1 2>&1 | cat -A
datamash: invalid numeric value in line 1 field 1: '1^M'$
```

That `^M` is a carriage return, and it sits inside the quotes. In a plain terminal it moves the cursor back to the start of the line, so the closing quote prints on top of the `d` in `datamash`, and what you actually read is `'atamash: invalid numeric value in line 1 field 1: '1`. You see "1 is not a number" and start doubting arithmetic. **The fix:** `tr -d '\r'` before datamash, and when an error makes no sense, pipe it through `cat -A`.

## Speed and memory: streaming, unless you ask it not to

Ten million rows, 89 MB, timed with `/usr/bin/time`:

| Command | Time | Peak memory |
| --- | --- | --- |
| `datamash sum 2` (no grouping) | 0.77 s | 2.5 MB |
| `datamash -g1 sum 2` on pre-sorted input | 0.68 s | 2.5 MB |
| `datamash -s -g1 sum 2` | 5.86 s | 720 MB |
| `awk '{s[$1]+=$2} ...'` (gawk 5.3.2) | 3.05 s | 4.2 MB |
| `datamash mean 2 median 2 sstdev 2` | 4.05 s | 470 MB |

On sorted input, datamash streams at about 15 million rows a second in 2.5 MB. With `-s` it sorts the whole file first (it calls `sort(1)` behind the scenes; `--sort-cmd` lets you swap in a different one), and the run peaked at 720 MB, twice as slow as awk's hash table. Median and quantiles have to hold every value too. So the advice to always use `-s` has a price: on files bigger than your RAM, sort once with `LC_ALL=C sort -t$'\t' -k1,1 -S 50%` and pipe the result to datamash without `-s`.

## The setup I'd actually use

```bash lh:norun
# Grouped stats on a TSV with a header row, safe defaults:
datamash -s -H --narm --format '%.2f' -g1 sum 2 mean 2 median 2 < data.tsv

# Quoted CSV in: convert with a real parser first.
mlr --icsv --otsv cat data.csv | datamash -s -H -g1 sum 2

# Is every row the same width? (Exit 1 if not.)
datamash check < data.tsv
```

And the rules, each with the failure it prevents:

- **Always `-s` with `-g`.** This prevents 7,995 regions, and a "monthly breakdown" that's really a concatenation accident.
- **Never feed it quoted CSV.** This prevents `"Smith` becoming a customer.
- **Use `--narm`, or check for `nan` first.** This prevents a `nan` total sitting next to a max that looks fine.
- **Use `--format '%.0f'` for anything over 14 digits.** This prevents 1.2345678901234e+14 bytes going into your capacity plan.

## Verdict

**Use it, always with `-s`.** It's tiny, it's in every distro's package manager, its arithmetic matched Python on ten million rows, and most bad input stops it with the exact line number. That's better than the awk one-liner it replaces, which turns a blank field into zero without a word. But its group-by does exactly what you typed, not what you meant, and it does it with exit 0. It survives a normal Tuesday, which is summing a column. It doesn't survive the bad Tuesday, which is `cat`-ing two months together and grouping. And on the Tuesday where the intern has sudo, the intern has aliased `datamash` to drop the `-s` "because it was slow", and the board deck now lists 8,010 regions.
