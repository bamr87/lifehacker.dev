---
title: "DR: IT’s Kind of Doctor"
description: "IT disaster recovery wakes the same machine. Ask a model to rebuild your notes, prompts, or datasets and you get a cousin who read the summary."
date: 2026-12-22
preview: /images/previews/dr-it-s-kind-of-doctor.svg
categories: [Field Notes]
tags: [ai, engineering]
author: amr
series: dr-for-your-life
excerpt: "A practiced DR drill is boring on purpose. Bit for bit, the patient wakes up as the same person. Your second brain, prompt folder, and home lab do not get that courtesy unless you keep the boring copies."
---
IT disaster recovery is the one medical specialty that brags about being boring. Two numbers, both cold: how much data you can afford to lose, and how long you can afford to be dark. If a region burns, you pull the state file, replay the write-ahead log, rehydrate the volumes, and run the same playbook you ran last Tuesday. A well-practiced drill is a success when nothing interesting happens. Bit for bit, hash for hash, the patient wakes up as the same person who went under.

That contract is why the rest of this site can afford to be a comedy. The jokes work because the machines, underneath, still do what the playbook said.

Then a lot of us hired a language model to remember our lives.

## Your stack is no longer just machines

If you run a home lab, a second brain, a folder of prompts named `final-FINAL-v3`, or an assistant that "knows how you like the weekly review," the real system is not the YAML. It is the trajectory: the corrections you made at 1 a.m., the edge case the harness learned to route around, the way one model's temperament filled in a sentence you never wrote down.

You can back up every skill file, every tool schema, every guardrail, and still fail to recover what actually ran the week. The blueprint stopped being the territory.

Run the same Ansible playbook twice and you get the same machine. Run the same prompt twice — especially after a model deprecation, a silent weight update, or a wiped context store — and you get a plausible cousin. It speaks with the same cadence. It cites the same rules. It fails in brand-new places and sounds confident about it. You did not restore the system. You cast an understudy who read the summary of the script.

## The part where asking a model to rebuild it breaks

The fracture gets worse when the data underneath disappears. A curated note archive. A year of labels you actually checked. The eval set that proved your agent still refused the same mistakes. The photos, the invoices, the recovery codes you meant to print.

You cannot ask a model to vibe that back into existence. Synthetic reconstruction of lost ground truth is a photocopy of a photocopy. Every missing nuance gets smoothed over by the model's priors until the recovered thing is a polished caricature of what you used to know. It will look complete. Completeness is the sales pitch. The missing bits are the ones you needed.

Nobody asks an accountant to vibe a missing ledger. You keep an immutable trail so you never have to guess what was true yesterday. Personal DR has to borrow that same unglamorous discipline.

This is Part 1 of **DR for Your Life**. Later notes will get specific about accounts, second brains, family records, cold copies, and the workflows you currently rent from a model. This one is the contract.

## Four rules you can apply before the next outage

Generation is for discovery. Recovery is for reconciliation. Draw a hard line between what is allowed to be probabilistic and what must stay deterministic.

- **Prompts and harnesses are compilers, not sources of truth.** Let the model draft. Commit what it produced: the schema, the migration, the verified config, the pinned artifact, the signed output. If you cannot restore the result without invoking a token, you do not have a backup. You have a vibe.
- **A guardrail is only real if its tests survive.** Keeping the system prompt is not recovery. Keeping the golden examples, the failure transcripts, and the eval suite is. After a rebuild, the question is not "does it sound like me?" It is "does it still refuse the same mistakes?"
- **Context needs a write-ahead log.** Memory, decisions, and overrides cannot live only in a chat history or an embedding store. If a decision changed how you operate — which vendor, which backup target, which prompt is canonical — write it in a plain file with a date. Future-you is a stranger. Treat them like one.
- **Datasets and personal records are crown jewels, not caches.** If you cannot re-derive a dataset, a second-brain export, or a folder of family documents from raw durable sources, it is not regenerable. It needs a cold copy, offline, that a model never gets to "improve."

The old DR asked: *can we bring the servers back?*

The DR this series is about asks: *can we prove the thing that wakes up is still ours, without asking it to hallucinate its own past?*

Let agents improvise the future. Never let them improvise the recovery.
