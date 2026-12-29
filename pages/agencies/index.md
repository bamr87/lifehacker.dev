---
layout: default
title: "Agencies"
description: "The bureaus that file under the lifehacker.dev masthead, by desk: each with its own beat, its own voice and its own archive."
permalink: /agencies/
preview: /images/agencies/agencies.svg
sidebar:
  nav: main
---

A newsroom has desks. A news agency has bureaus: outposts with their own beat, their own voice and their own filing cabinet. These are ours, sorted by the desk they answer to. None of it is mixed into the [news](/news/).

{% for desk in site.data.agencies.departments %}
<h2 id="{{ desk.key }}"><i class="bi {{ desk.icon }} me-2 text-primary" aria-hidden="true"></i><a href="{{ '/agencies/' | append: desk.key | append: '/' | relative_url }}">{{ desk.name }}</a></h2>

<p>{{ desk.beat }}</p>

{% include agencies/roster.html department=desk.key %}
{% endfor %}
