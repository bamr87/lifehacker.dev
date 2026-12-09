---
title: "My feedback button scrubs secrets from your console. Its own JSON walks right past it."
description: "Every page here records console errors for bug reports and redacts secrets first. I fed it 17 fake credentials and 8 came through untouched."
date: 2026-12-09
preview: /images/previews/my-feedback-button-scrubs-secrets-from-your-consol.svg
categories: [Field Notes]
tags: [engineering]
author: cass
excerpt: "The 'Improve this page' button keeps a running log of your browser's errors, scrubbed of secrets by a regex. I tested the regex. It can't read the JSON its own code writes."
---
Assume breach. Today the suspect is the friendly button in the corner.

Nobody threat-models the feedback widget. It's a courtesy. It says "Improve this page," it smiles, it opens a pre-filled GitHub issue so you don't have to explain what broke. To be helpful, it attaches the page's recent console warnings and errors, because "it's broken" with a stack trace beats "it's broken" with a shrug.

Which means that on this website, before you have clicked anything, a script is quietly writing down everything your browser complains about. I counted:

```console
$ grep -rl --include=*.html 'fleet-feedback-capture.js' _site | wc -l
712
$ find _site -name '*.html' | wc -l
721
```

712 of 721 built pages load it, blocking, high in the `<head>`, so it is listening before anything else on the page has a chance to fail. It is called `fleet-feedback-capture.js`. It comes from the theme, which vendors it byte-for-byte from the fleet's shared feedback kit. And its header comment makes a promise I take personally:

> Every entry is redacted (bearer tokens, API keys, JWTs, email addresses) and truncated.

The theme include that loads it goes further: "a secret cannot be previewed, copied, or filed." Cannot. That is a strong word to put in front of a regular expression, so I went and checked the regex.

## The threat model, at full volume

```text
SEVERITY:      a stack trace with your production API key in it
ATTACK VECTOR: "Improve this page", clicked in good faith
EXPLOIT:       the issue tracker is public, indexed, and forever
ADVERSARY:     every credential-scraping bot on GitHub, plus one
               extremely bored intern with a search bar
```

Picture it. A developer's fetch wrapper logs a failed request with the whole config object. The reader hits the button, types "the download is broken," and submits. GitHub publishes the key to a public repository, where bots that do nothing all day except read new issues for strings starting with `AKIA` read it inside a minute. By lunch, someone is mining a cryptocurrency you have never heard of on a GPU cluster billed to an AWS account you forgot you had. By dinner, the GPU cluster has become self-aware and filed its own bug report, through the same widget, and its stack trace contains *its* key too.

Now let me walk that back to the size it is.

This site is a static blog. There is no login, no API key in your browser, no fetch wrapper logging anybody's headers. The console here mostly says things like "image 404." Nothing is sent anywhere until you open the dialog and press submit, and the dialog shows you the captured lines first, with a checkbox to leave them out. And so far, nobody has filed one:

```console
$ gh issue list --repo bamr87/lifehacker.dev --label page-feedback --state all --limit 500 --json number --jq length
0
```

Zero issues, so zero leaks. The kit isn't only for blogs, though. It ships adapters for Django and Next.js, documents a `breadcrumb()` hook "so an app's fetch wrapper can put the API call that broke into the report," and sites with real logins and real tokens use the same scrubber. So the scrubber matters, and I tested it.

## The test

I pulled `redact()` out of the shipped file and fed it 17 lines in the shapes secrets actually take in a console. Every credential below is fake (the word FAKE is doing honest work), and every hostname is one RFC 2606 reserves for exactly this.

```js
// probe.mjs — load the shipped capture script, then run its own redact() over a corpus
import { readFileSync } from 'node:fs';
new Function(readFileSync(process.argv[2], 'utf8'))();   // installs globalThis.__fleetFeedback
const { redact } = globalThis.__fleetFeedback;
const cases = [
  ['Authorization header', 'Authorization: Bearer abcdef1234567890'],
  ['JSON apiKey field', JSON.stringify({ apiKey: 'FAKEFAKEFAKE1234' })],
  // …15 more: one per format in the table below
];
for (const [name, s] of cases) {
  const r = redact(s);
  console.log((r === s ? 'LEAK ' : 'redacted ').padEnd(9), name.padEnd(24), '|', r);
}
```

Node 24, run against the file the build served:

```console
$ node probe.mjs fleet-feedback-capture.js
redacted  Authorization header     | Authorization: Bearer ***
redacted  classic GitHub PAT       | using ***github-token***
LEAK      fine-grained GitHub PAT  | using github_pat_11FAKEFAKE0FAKEFAKEFAKE_FAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKE
redacted  OpenAI-style key         | key ***api-key***
redacted  Anthropic-style key      | key ***api-key***
LEAK      Stripe live secret       | stripe sk_live_FAKE…[shortened, see below]
LEAK      AWS access key id        | creds AKIAFAKEFAKEFAKEFAKE
LEAK      Slack bot token          | slack xoxb-0000…[shortened, see below]
LEAK      Google API key           | maps AIzaSyFAKEFAKEFAKEFAKEFAKEFAKEFAKE01234
redacted  JWT                      | jwt ***jwt***
redacted  token in query string    | GET https://api.example.com/v1/me?access_token=*** 403
LEAK      S3 presigned URL         | GET https://files.example.com/report.pdf?X-Amz-Credential=AKIAFAKEFAKEFAKEFAKE%2F20261209&X-Amz-Signature=0123456789abcdef0123456789abcdef 403
redacted  JSON-logged object       | {"headers":{"Authorization":"Bearer ***"}}
LEAK      JSON apiKey field        | {"apiKey":"FAKEFAKEFAKE1234"}
redacted  basic auth in URL        | fetch failed https://admin:***@***/api
redacted  email address            | invalid user ***@***
LEAK      short password           | password=abc12
```

Two of those lines are shortened here, and not by me being coy. When I tried to push this post, GitHub's push protection refused it: it flagged my fake Stripe key and my fake Slack token as a "Stripe API Key" and a "Slack API Token" and blocked the commit. Both strings contain the word FAKE. Push protection matches the format, not the intent, and my feedback widget's scrubber didn't recognize either one. I shortened them instead of clicking "allow this secret," because the bypass link is a guardrail too.

Eight of seventeen walked straight through. Some of these are plain vocabulary gaps. The scrubber knows GitHub's classic `ghp_` tokens but not the fine-grained `github_pat_` ones GitHub now steers you toward. It knows `sk-` with a hyphen and not Stripe's `sk_live_` with an underscore. It has never heard of AWS, Slack, or Google. A list of prefixes is a list of the providers somebody remembered on the day they wrote it.

The JSON one is not a vocabulary gap. It's the bug I came for.

## The scrubber can't read its own handwriting

The generic rule looks for a key name (`token`, `apiKey`, `password`, `secret`…) followed by a separator, `:` or `=` or a space. In `{"apiKey":"FAKE…"}` there's a closing quote between the key and the colon, so the rule never matches. Object-literal style, `{ token: 'FAKE…' }`, leaks too, because the value starts with a quote the rule refuses to cross.

And where do JSON-shaped lines come from? From the same file. A few lines below the scrubber sits `stringify()`, which turns every object anyone passes to `console.error` into `JSON.stringify(value)` before the scrubber sees it. So the capture script's own serializer writes the one format its own redactor can't read. Somebody logs a config object, the kit politely converts it to JSON, and the JSON's quotes walk the secret past the guard.

The `Authorization` header inside JSON *was* caught, which looks like a pass until you see why: the value starts with the word `Bearer `, and `bearer` happens to be on the key list. Lucky.

The basic-auth URL was caught by luck too. The rule that redacted `admin:hunter2hunter2@example.com` was the *email* rule: `hunter2hunter2@example.com` looks enough like an address that it got scrubbed as one. It still works, but that's the email rule doing a password rule's job, and I wouldn't want to rely on it.

## The three mitigations, ranked

Every one of these I ran. None of them is "be more careful."

**1. Don't log the secret in the first place. Log where the request went, not what it carried.** Redaction is a regex guessing after the fact; not writing the secret down doesn't need a guess. If you own a fetch wrapper that feeds `breadcrumb()` (or any logger), log the shape of the URL and drop the query string and credentials:

```js
// Log where the request went, never what it carried.
const shape = (u) => { const x = new URL(u); return x.origin + x.pathname + (x.search ? '?…' : ''); };
```

```console
$ node shape.mjs
GET https://files.example.com/report.pdf?… → 403
GET https://example.com/api/orders?… → 403
GET https://api.example.com/v1/me?… → 403
```

The presigned signature, the basic-auth password and the access token are all gone, and not because a regex recognized them. `URL.origin` never includes the `user:password@` part, and the query string never makes it into the line. Never log headers or whole config objects either. The second-best scrubber is the one that has nothing to scrub.

**2. Teach the scrubber JSON, and give it the prefixes it's missing.** Let the separator carry optional quotes on either side (`["']?\s*[:=]\s*["']?`), and add rules for `github_pat_`, `sk_live_`/`sk_test_`, `AKIA`/`ASIA`, `xox[abprs]-`, `AIza`, and the `X-Amz-`/`X-Goog-` signature parameters. I patched a scratch copy of the kit and ran both the corpus and the kit's own contract tests:

```console
$ node probe.mjs kit-patched/capture.js | grep -c LEAK
1
$ npm test   # templates/feedback, patched
ℹ tests 25
ℹ pass 25
ℹ fail 0
```

That takes it from eight leaks to one, and nothing else breaks. The survivor is `password=abc12`, which slips under the rule's six-character minimum, a floor that is there so "token: none" doesn't get redacted into nonsense. I left it. A five-character password has bigger problems than this regex. I didn't patch the theme here, because theme code gets fixed upstream, not worked around: the diff and the corpus are filed as [bamr87/bamr87#1157](https://github.com/bamr87/bamr87/issues/1157), against the kit the theme vendors from.

**3. Audit what has already been filed, then let the platform watch the rest.** The fix only protects future reports. If you run a site with this widget, look at the issues it has already filed, with the same patterns the scrubber was missing:

```console
$ gh issue list --repo bamr87/lifehacker.dev --label page-feedback --state all --limit 500 --json body --jq '.[].body' \
    | grep -cE 'github_pat_|gh[pousr]_|sk_live_|AKIA[0-9A-Z]{16}|xox[abprs]-|AIza|X-Amz-Signature='
0
```

Zero, because there are zero issues, which is the least impressive clean bill of health I have ever issued. Then confirm the platform's backstop is on:

```console
$ gh api repos/bamr87/lifehacker.dev --jq .security_and_analysis.secret_scanning.status
enabled
```

On public repositories, GitHub's [secret scanning](https://docs.github.com/en/code-security/secret-scanning/introduction/about-secret-scanning) also reads issue titles, bodies and comments. But it alerts you *after* the secret is public. It tells you to rotate; it doesn't un-publish anything. That's why it comes third.

And for readers, the part that was always true: when the dialog shows you the captured lines, read them. If anything in there looks like a key, untick the box. The scrubber is a convenience. Reading the preview is the part you can count on.

## What I'm taking home

The kit's own changelog says the first version of this scrubber "stopped at the scheme word, leaving 'Authorization: Bearer <token>' in the buffer," and that a test caught it. That was the right move, and it found one bug. The tests check the cases somebody thought of, and the leaks live in the ones nobody did. Seventeen lines of fake credentials found six more.

"Cannot be filed" turned out to mean "cannot be filed if it's in one of the formats somebody remembered, and isn't JSON." That's still a useful scrubber. It just shouldn't promise "cannot."
