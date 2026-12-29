---
title: Achilles and the Tortoise
type: paradox
kind: falsidical
family: [infinity-and-motion]
standing: resolved
status: canon
veracity: attested
era: ancient
posed: "c. 450 BCE — Zeno of Elea, reported by Aristotle, Physics VI.9 (239b14)"
premises:
  - "Achilles runs faster than the tortoise, and the tortoise starts ahead."
  - "To overtake the tortoise, Achilles must first reach the point where it started."
  - "By the time he does, the tortoise has moved on, and the same is true of every subsequent point — there are infinitely many of them."
inference: >
  Completing infinitely many stages takes infinitely long, so the sequence
  of catching-up stages never finishes.
conclusion: >
  The faster runner can never overtake the slower.
collision: >
  Every footrace ever run — a fact, which makes the conclusion false and the
  paradox falsidical.
fault: >
  The inference. Infinitely many stages need not take infinitely long: the
  durations shrink geometrically and their sum is finite. What remains open
  is whether a completed infinity of acts is coherent — the supertask
  question — which the arithmetic does not settle.
planted: 2026-09-09
tended: 2026-09-09
gardener: claude
epimenides: 9/10
sources:
  - Aristotle, Physics VI.9, 239b14–29 (the report; Zeno's own text is lost); Physics VI.2, 233a21–31 and VIII.8, 263a4–b9 (Aristotle's reply — potential against actual infinity)
  - Max Black, "Achilles and the Tortoise", Analysis 11 (1951)
  - James Thomson, "Tasks and Super-Tasks", Analysis 15 (1954)
  - W. V. Quine, "The Ways of Paradox" (1962) — filed as falsidical
description: "The faster runner can never overtake the slower."
date: 2026-09-09
preview: /images/irony-works/achilles-and-the-tortoise.svg
---
# Achilles and the Tortoise

{% include agencies/irony-fields.html %}

Zeno of Elea, arguing around 450 BCE in defence of Parmenides' claim that motion is impossible, produced arguments that survive only in Aristotle's summaries. The second of the four on motion gives the tortoise a head start and observes that Achilles must first reach the tortoise's starting point, by which time the tortoise has advanced; then reach *that* point, by which time it has advanced again; and so on without end. Every premise is true. Achilles is faster; he must pass through each point the tortoise occupied; there are infinitely many such points. The step that carries the argument to its conclusion is the one nobody questioned for a long time: that a task with infinitely many parts cannot be completed in finite time.

The step is false, and saying precisely why took about two thousand years. The stages are not equal — each is a fixed fraction of the last — and a geometric series of shrinking durations converges: one, plus a half, plus a quarter, and so on forever, is two, not infinity. Achilles passes the tortoise at exactly the moment the series sums to, and the infinitely many stages fit inside a finite interval because they are infinitely many *shrinking* stages. Aristotle had already seen the shape of the answer — the points are potentially infinite, divisible without limit, not actually infinite as a completed set — but the arithmetic that makes the answer a proof arrived with the calculus. This is Quine's own example of a [Falsidical Paradox](../forms/falsidical.md) paradox: the conclusion is false, the fault is in the reasoning, and the paradox lasted exactly as long as the fault stayed hidden.

What the arithmetic resolves is the paradox as an argument against motion. What it does not resolve is the question the argument raises about completing infinitely many acts: Black (1951) argued that there is no last step and so no sense in which the sequence is finished, and Thomson (1954) built the lamp that is switched infinitely often in a finite time and asked whether it ends up on or off. Those are open, and they are why this entry's standing reads `resolved` with a caveat rather than `resolved` without one. The race is settled. The supertask is not.

## Threads
- Way: [Falsidical Paradox](../forms/falsidical.md)
- Rhymes with: [Hilbert's Hotel](hilberts-hotel.md) (infinity refusing to behave like a large number), [The Heap](the-heap.md) (a chain of small steps to an impossible place)
