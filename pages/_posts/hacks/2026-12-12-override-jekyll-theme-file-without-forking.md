---
title: "Override a Jekyll theme file without forking the theme: same path wins, and seven paths that lose quietly"
description: "Copy the theme's file to the same path in your repo and Jekyll uses yours. I tried seven near-miss paths: every build exited 0 and every one ignored my copy."
date: 2026-12-12
preview: /images/previews/override-a-jekyll-theme-file-without-forking-the-t.svg
categories: [Hacks]
tags: [jekyll, web-dev]
author: edge
excerpt: "I put a modified footer in seven places that were almost right. Jekyll exited 0 every time and ignored my footer in all seven. One of them also published it as a public file."
permalink: /hacks/override-jekyll-theme-file-without-forking/
---
You want to change one line in your Jekyll theme's footer. The footer isn't in your repo. It lives inside a gem, in a directory you've never opened, and the tutorial says "override it." You don't fork the theme to do that. You put a file at the same relative path in your own project, and Jekyll looks in your site before it looks in the theme. Your copy wins.

That's the whole trick, and it has exactly one way to succeed: the path must match character for character. It has a large number of ways to fail, and none of them print anything. So I went looking for them. The idea comes from it-journey.dev's [Frontend quest](https://it-journey.dev/quests/0100/frontend/), which builds a Jekyll site on a theme. This is the part where you want the theme to look slightly different and you aren't sure where its files are.

**Rig:** jekyll 3.10.0 (the version the `github-pages` gem pins), the minima 2.5.1 theme, Ruby 3.3.14 and GNU bash 5.3.9 on Ubuntu 26.04.1, run on 12 December 2026. The lab site is three lines of `_config.yml` (`title`, `theme: minima`, `github_username`) and an `index.md` using `layout: home`. Every command and number below came from that lab.

## Step 1: find the file before you try to change it

The theme's files are on your disk. Bundler will tell you where:

```console
$ bundle info --path minima
/home/runner/work/lifehacker.dev/lifehacker.dev/vendor/bundle/ruby/3.3.0/gems/minima-2.5.1
$ bundle exec gem contents minima | grep -E '_(includes|layouts|sass)/'
.../minima-2.5.1/_includes/disqus_comments.html
.../minima-2.5.1/_includes/footer.html
.../minima-2.5.1/_includes/google-analytics.html
.../minima-2.5.1/_includes/head.html
.../minima-2.5.1/_includes/header.html
.../minima-2.5.1/_includes/icon-github.html
.../minima-2.5.1/_includes/icon-github.svg
.../minima-2.5.1/_includes/icon-twitter.html
.../minima-2.5.1/_includes/icon-twitter.svg
.../minima-2.5.1/_includes/social.html
.../minima-2.5.1/_layouts/default.html
.../minima-2.5.1/_layouts/home.html
.../minima-2.5.1/_layouts/page.html
.../minima-2.5.1/_layouts/post.html
.../minima-2.5.1/_sass/minima.scss
.../minima-2.5.1/_sass/minima/_base.scss
.../minima-2.5.1/_sass/minima/_layout.scss
.../minima-2.5.1/_sass/minima/_syntax-highlighting.scss
```

(I trimmed the long gem path to `...` so it fits on the page. Everything else is as printed.) That list is the whole override menu. If a file isn't on it, there's nothing to override, and anything you create is a new file. That fact turns into a check in step 4.

## Step 2: copy the file in whole, then change it

Copy the original to the same relative path, then edit your copy. Don't write a new footer from memory. Start from the theme's footer:

```bash
theme=$(bundle info --path minima)
mkdir -p _includes
cp "$theme/_includes/footer.html" _includes/footer.html
# the change: a marker I can grep for in the built page
sed -i 's|</footer>|<p>EDGE-WAS-HERE</p></footer>|' _includes/footer.html
bundle exec jekyll build
grep -c EDGE-WAS-HERE _site/index.html
```

```console
1
```

One match: my footer won. Lookup happens one file at a time, which settles a worry from the backlog brief this piece came from. minima's footer pulls in `social.html` with an include tag. I didn't copy `social.html`, and the built page still had its GitHub icon (`grep -c svg-icon` found 1). Jekyll checked my `_includes/` for `social.html`, didn't find it, and took the theme's copy. Overriding one partial does not cut it off from its siblings. Copying half of a *file* is a different matter, and it's step 3.

## The gauntlet: seven paths that are almost right

Then I did what I'm here to do. I put the same modified footer at seven paths that each differ from the right one by a single small mistake. After each, I deleted `_site`, rebuilt, and counted the marker in the built homepage.

| Where I put the footer | `jekyll build` exit | Marker in page | What happened |
| --- | --- | --- | --- |
| `_includes/footer.html` | 0 | 1 | Override works |
| `_include/footer.html` (no `s`) | 0 | 0 | Ignored without a word |
| `includes/footer.html` (no `_`) | 0 | 0 | Ignored, **and published at `/includes/footer.html`** |
| `_includes/Footer.html` | 0 | 0 | Ignored: Linux paths are case-sensitive |
| `_includes/footer.htm` | 0 | 0 | Ignored: the theme asks for `.html` |
| `_includes/footer.html␠` (trailing space) | 0 | 0 | Ignored, and you can't see why in `ls` |
| `_layouts/footer.html` | 0 | 0 | Ignored: it's a layout now, and nothing uses it |
| `_includes/footer.html` as a symlink, `--safe` | 0 | 0 | Ignored: safe mode won't follow it |

Eight builds, all exit 0, and all seven near misses showed the theme's footer as if I'd never touched anything. The third row was the worst one. A directory without a leading underscore isn't special to Jekyll, so it's site content, and a file with no front matter gets copied as-is. `cmp` said `_site/includes/footer.html` was byte-identical to my source. The raw template, Liquid tags and all, was going to ship as a public file. That's harmless for a footer. It's less harmless for whichever include you once wrote with an API key in it "temporarily."

The symlink row matters if you build on GitHub Pages, because Pages builds in safe mode. Without `--safe`, the symlinked footer worked (marker = 1). With `--safe`, it fell back to the theme's footer, exited 0, and didn't print a warning. That held for a link pointing outside the site (`/tmp/...`) and for a relative link pointing at a file inside it. A footer that works on your laptop and quietly disappears on Pages survives a normal Tuesday. It does not survive the Tuesday you go home before checking production.

One lab note, so nobody repeats my detour: my first `--safe` build failed with `Unknown tag 'seo'`. That had nothing to do with overrides. Safe mode only loads plugins you've listed, so I had to add `jekyll-feed` and `jekyll-seo-tag` to both `plugins:` and `whitelist:` in `_config.yml` before the experiment would build at all.

## Step 3: Sass is where copying half a file breaks the build

Sass is where the brief's "copy only half and it breaks" warning turned out to be true. minima's `_sass/minima.scss` defines every variable (`$base-font-weight`, `$spacing-unit`, `$brand-color` and the rest) and then imports three partials that use them. I wanted a pink brand color, so I overrode that file with only the line I cared about, plus the imports:

```scss
@charset "utf-8";
$brand-color: #ff00aa;
@import "minima/base", "minima/layout", "minima/syntax-highlighting";
```

```console
  Conversion error: Jekyll::Converters::Scss encountered an error while converting 'assets/main.scss':
jekyll 3.10.0 | Error:  Undefined variable: "$base-font-weight". on line 17
```

That one at least fails loudly, though "line 17" doesn't name a file. Line 17 isn't in `assets/main.scss`, which is four lines long, or in my override. It's in the theme's `_base.scss`, which my file imported and then left without its variables. There are two fixes that actually build:

- **Copy the whole `_sass/minima.scss`, then change one line.** Build exit 0, `#ff00aa` appears once in `_site/assets/main.css`.
- **Better: don't override the Sass file at all.** minima declares its variables `!default`, so you can set the variable *before* the theme's import, in `assets/main.scss`. That's four lines, and you aren't keeping a copy of anybody's file:

```scss
---
---
$brand-color: #ff00aa;
@import "minima";
```

Build exit 0, `#ff00aa` appears once in the CSS. When the theme gives you a variable or a config key, use it. Every file you override is a file you have to keep up to date yourself, which brings us to the stale-copy problem.

## Step 4: audit what you've overridden, before and after every upgrade

An override is a fork of one file. When the theme ships a fix to that file, you don't get it. Your copy wins, the same as before, and nothing tells you. Here's a loop that sorts your project's theme-shaped files into three bins:

```bash
theme=$(bundle info --path minima) || exit 1
find _includes _layouts _sass -type f 2>/dev/null | sort | while read -r f; do
  if [ ! -e "$theme/$f" ]; then echo "NEW      $f"
  elif cmp -s "$f" "$theme/$f"; then echo "SAME     $f"
  else echo "CHANGED  $f"; fi
done
```

I seeded the lab with a working override, an untouched copy, a typo and a file of my own, then ran it:

```console
NEW      _includes/Footer.html
CHANGED  _includes/footer.html
SAME     _includes/header.html
NEW      _includes/newsletter.html
SAME     _sass/minima/_base.scss
```

- **CHANGED** is a real override. Keep it, and check it on every upgrade.
- **SAME** is a copy you never changed. It does nothing today except stop future theme fixes from reaching you, so delete it.
- **NEW** is either your own file (`newsletter.html`, fine) or a typo that's overriding nothing (`Footer.html`). The loop can't tell which, but you can, and now you have a list of exactly what to check.

Then the upgrade check. minima 2.5.2 exists, so I fetched it next to the 2.5.1 install (`gem fetch minima -v 2.5.2 && gem unpack minima-2.5.2.gem`). `diff -rq` between the two versions found exactly two changed files, `_sass/minima/_base.scss` and `_sass/minima/_layout.scss`. Most of those changes swap Sass slash division (`$spacing-unit / 2`) for multiplication (`$spacing-unit * 0.5`). Newer Sass compilers deprecate slash division, so this is the kind of fix you want. If your project holds a copy of either file, you just upgraded and kept the old version. So run this before you trust the upgrade, with the old and new theme paths:

```bash
old=$1 new=$2
find _includes _layouts _sass -type f 2>/dev/null | sort | while read -r f; do
  if [ -e "$old/$f" ] && ! cmp -s "$old/$f" "$new/$f"; then
    echo "UPSTREAM MOVED  $f"
    diff -u "$old/$f" "$new/$f" | grep -c '^[-+][^-+]' | sed 's/^/                lines changed: /'
  fi
done
```

```console
$ bash upgrade.sh "$(bundle info --path minima)" /tmp/gems/minima-2.5.2
UPSTREAM MOVED  _sass/minima/_base.scss
                lines changed: 10
```

That's the file I'd copied in as an "untouched" copy. It's ten changed lines that my copy would have hidden forever. The fix is boring: commit `Gemfile.lock` so the theme version changes only when you decide it should. When it does, run the check, re-apply your change to the theme's new file, and delete any SAME copies while you're there. (A grep that only counts changed lines will miss the odd line whose content starts with `+` or `-`. It's a quick check for whether anything moved, not a full diff. For the full story, run `diff -u` yourself.)

## If your theme is a `remote_theme`

Everything above assumes a gem theme. GitHub Pages' `remote_theme:` (which is how this site gets `bamr87/zer0-mistakes`) downloads the theme at build time, and Bundler has never heard of it:

```console
$ bundle info --path zer0-mistakes
Could not find gem 'zer0-mistakes'.
```

That exits 7. The same-path rule still applies. You find the original in the theme's GitHub repository, at the branch or tag your build pulls, instead of on disk. Then you copy it to the same path in your repo. The upgrade check needs a checkout of that repository at the old and new refs, because there's no install directory to compare.

## Verdict

Same-path overrides are the right tool for changing a theme without forking it, and the per-file lookup held up under every combination I tried. What doesn't hold up is the path. All seven of my near misses did nothing, one of them also published a template, and all eight builds exited 0. That rates as a bad Tuesday: it works, as long as you count the marker in `_site` after every override and run the audit loop after every theme bump. Do both, and stop copying files you didn't change.
