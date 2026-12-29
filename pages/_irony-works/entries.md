---
title: All entries
description: "Every entry in the vault, grouped by branch, with the fields that qualified it."
permalink: /irony-works/entries/
nav_order: 10
preview: /images/irony-works/entries.svg
---

Every irony states an **expectation** and a **reversal**; every paradox states **premises**, an **inference**, a **conclusion**, and the **collision** that makes it unacceptable. A candidate that cannot fill its fields is not an entry — it goes to the compost with a verdict, as [merely unfortunate](compost/the-merely-unfortunate.md) or [merely puzzling](compost/the-merely-puzzling.md).

{% assign branches = site["irony-works"] | where_exp: "e", "e.section" | sort: "nav_order" %}
{% for b in branches %}
<h2 id="{{ b.section }}"><a class="text-decoration-none" href="{{ b.url | relative_url }}">{{ b.title }}</a></h2>
<p>{{ b.description }}</p>
{% include agencies/irony-entries.html section=b.section %}
{% endfor %}
