---
title: How a storybook gets made
description: "The pipeline behind the storybooks: a story engine that checks its own meter, prompt-driven watercolor plates, and a bookshelf built from Markdown."
layout: default
permalink: /books/about/
---

**drsai**, the engine behind the storybooks, is a children's book platform: every book on these shelves is written with AI assistance, illustrated by AI image models, and published as a real, readable picture book on GitHub Pages.

## Where the parts live

| Part | Where |
|---|---|
| The books | [`pages/_books/`](https://github.com/bamr87/lifehacker.dev/tree/main/pages/_books) in this site's repository, published under [/books/](index.md). |
| The story engine and the tools | [`agencies/drsai/`](https://github.com/bamr87/lifehacker.dev/tree/main/agencies/drsai) in the same repository: the engine in Python, and the scripts that import and illustrate a book. |
| The theme | [zer0-mistakes](https://github.com/bamr87/zer0-mistakes). Its `books` layouts and components turn Markdown into a picture book. |

## The words

The [drsai story engine](https://github.com/bamr87/lifehacker.dev/tree/main/agencies/drsai/drsai) generates Seuss-style verse and prose with OpenAI models (Anthropic and xAI are supported too), then validates what comes back: a scansion engine checks anapestic tetrameter, a rhyme checker scores the couplets. Drafts get refined by hand in the book's content repo — the AI is the pen, not the author.

## The pictures

Each story page carries an `illustrations:` list in its front matter: three scenes per story (Setup → Mystery → Resolution), each with a self-contained prompt that quotes the book's **style and character bible** verbatim, so Deputy Dodge wears the same oversized tan hat in July as he does in January.

Missing scenes are rendered with the OpenAI Images API by [`tools/generate_illustrations.py`](https://github.com/bamr87/lifehacker.dev/blob/main/agencies/drsai/tools/generate_illustrations.py); every story's colophon (the "How the illustrations were made" fold at the bottom) shows the exact prompts, so the art is reproducible and the process is transparent.

## The book

The [zer0-mistakes theme](https://github.com/bamr87/zer0-mistakes) provides the `books` collection: a landing page with cover hero and table of contents, immersive story pages with a storybook serif and full-width plates, and prev/next navigation that reads cover to cover. Content is imported from the book's repo by [`tools/import_dodge_and_reena.py`](https://github.com/bamr87/lifehacker.dev/blob/main/agencies/drsai/tools/import_dodge_and_reena.py) — stories in, book out.

## Read the test book

[**Deputy Dodge & Ranger Reena: Adventures of a Lifetime**](dodge-and-reena/index.md) — twelve gentle mysteries in the desert town of Dusty Gulch, one for every month of the year.
