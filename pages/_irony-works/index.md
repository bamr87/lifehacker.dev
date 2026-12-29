---
title: Irony Works
subtitle: "Expectation, reversed. Recursively."
description: "An encyclopedia of irony and paradox whose every entry must state its expectation and its reversal, so that irony can be checked."
permalink: /irony-works/
---

{% assign entries = site["irony-works"] %}
{% assign hero = entries | where_exp: "e", "e.relative_path contains '/the-kodak-moment.md'" | first %}
{% assign branches = entries | where_exp: "e", "e.section" | sort: "nav_order" %}

<div class="irony-specimen p-4 mb-5" markdown="0">
  <p class="small text-uppercase text-body-secondary mb-2">The specimen case</p>
  <h2 class="mt-0 mb-3"><a href="{{ hero.url | relative_url }}">{{ hero.title }}</a></h2>
  <dl class="mb-0">
    <dt>Expectation</dt><dd>{{ hero.expectation }}</dd>
    <dt>Reversal</dt><dd class="mb-0">{{ hero.reversal }}</dd>
  </dl>
</div>

## What counts as an entry

Rain on a wedding day is weather. A meteorologist rained out of her own wedding is closer. A meteorologist rained out of the wedding she scheduled **using her own forecast** — that's an entry.

Irony is not a mood. It is an **expectation** and a **reversal** that comments on it. Because that structure is mechanical, it can be required: a candidate that cannot fill both fields is not irony. It is merely unfortunate, and it goes to the [compost](compost/index.md) with a verdict. A [paradox](paradoxes/index.md) runs the same discipline on reasoning: **premises** a reader accepts, an **inference** the reader cannot fault, a **conclusion** the reader refuses, and the **collision** that makes it unacceptable.

## The branches

<div class="row row-cols-1 row-cols-sm-2 row-cols-lg-3 g-3 mb-5" markdown="0">
{% for b in branches %}
  {% assign dir = "/" | append: b.section | append: "/" %}
  {% assign filed = entries | where_exp: "e", "e.relative_path contains dir" | where_exp: "e", "e.section == nil" %}
  <div class="col">
    <div class="card h-100 position-relative">
      <div class="card-body">
        <h3 class="h6 mt-0 mb-1"><i class="bi {{ b.icon }} me-2 branch-{{ b.section }}" aria-hidden="true"></i><a class="stretched-link text-decoration-none" href="{{ b.url | relative_url }}">{{ b.title }}</a></h3>
        <p class="small text-body-secondary mb-0">{{ b.description }} <span class="text-nowrap">({{ filed.size }})</span></p>
      </div>
    </div>
  </div>
{% endfor %}
</div>

## Recently planted

{% assign planted = entries | where_exp: "e", "e.planted" | sort: "date" | reverse %}
{% for e in planted limit: 6 %}
- [{{ e.title }}]({{ e.url | relative_url }}) — {{ e.date | date: "%B %-d, %Y" }}
{% endfor %}

Or read [all entries](entries.md) in one list.

## Grown by machine, curated by hand

An engine proposes candidates, an adversarial gate scores them on five axes, and survivors wait in the [nursery](nursery/index.md) until a person merges them. The gate for ironies is the [Alanis Gate](mirrors/alanis-gate.md): its inaugural session composted the entire tracklist of the song it is named after, and the song itself is canon. [How it grows](how-it-grows.md) has the whole cycle.

The source is a vault of Markdown that opens in [Obsidian](https://obsidian.md), and this site is that same vault: the files are [public on GitHub](https://github.com/bamr87/lifehacker.dev/tree/main/pages/_irony-works). Entries are licensed [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
