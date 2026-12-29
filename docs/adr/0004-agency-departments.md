# ADR 0004 — The agencies are grouped into desks, and a desk carries its own style; 1987, Irony Works and Storybooks are published

- **Status**: proposed
- **Date**: 2026-12-28
- **Deciders**: the maintainer (direction of 2026-12-28), who accepts it by merging; recorded by Claude Code
- **Related**: [ADR 0002](0002-agencies.md) (the trees), [ADR 0003](0003-agencies-as-collections.md) (an agency is a collection); [constitution § 9](../constitution.md#9-agencies) rule 4; features LHD-009, LHD-010, LHD-013 and LHD-014; PRD FR8

## Context

The registry held six agencies in a flat list. One, Wargames, could be read on this site. Two are networks still served from their own sites, with no link to them from here. Three (1987, Irony Works, drsai) were public nowhere: their old addresses return 404. The maintainer asked for the agencies to be grouped into departments that can carry their own theme and style, with everything reachable from the web.

Three constraints shaped the answer. zer0-CMS finds and tests agency trees by the path `agencies/<key>`, so moving the trees into department directories would break it. The CI build copies no `_layouts/` of ours and theme files are not patched here, so a style can use only the theme's own extension points. A mirror is still written elsewhere, so [ADR 0003](0003-agencies-as-collections.md) forbids publishing it here.

## Decision

1. **A department is data, not a directory.** `_data/agencies.yml` gains a `departments:` list, and every agency names one in `department:`. The trees do not move. Readers see a department as a *desk*.
2. **Three desks.** Training (Wargames), Reference (1987, Year of AI, AI World View) and Arts (Irony Works, Storybooks).
3. **A desk's key names all its parts**: its page `/agencies/<key>/`, its stylesheet `assets/css/agencies/<key>.css`, its banner `assets/images/agencies/<key>.svg` and its menu entry.
4. **A page wears its desk's style through one key.** `department:` is set by the agency's `defaults:` scope in `_config.yml`. The theme's `custom/head.html` hook reads it, links the desk's stylesheet and opens the page in the desk's skin (one of the theme's own, already checked for contrast) unless the reader has picked a skin. The `custom/body-start.html` hook adds a bar naming the desk and its agencies.
5. **What one agency alone needs goes in its own stylesheet**, through the theme's per-page `styles:` key. The site-wide `user_overrides` switch goes, with the empty script it forced on every page. This replaces decision 6 of ADR 0003.
6. **1987, Irony Works and drsai are published**, at `/1987/`, `/irony-works/` and `/books/`. drsai's collection is named `books` because the theme's book layouts read `site.books` and link to `/books/`; readers see the agency as Storybooks.
7. **An agency that is not published here is linked where it is served.** Its row on the desk and in the sitemap goes to its `live_url`, member by member for a network.
8. **The harness checks the wiring.** `lint_agencies.rb` fails when an agency has no desk or no public address, when a desk lacks a page, stylesheet, banner, skin or menu entry, or when a published agency's scope names a different desk from its row.

Changes made to the published content: 1987's topic pages gained a `description:` (from the agency's own index), lost a `category:` that repeated their folder, and date their event in `event_date:`, because `date:` made the theme print "Published May 08, 1987". Irony Works' wikilinks became relative Markdown links, which Obsidian also follows, and each entry now prints the fields that qualify it. Its publish step edits the vault in place instead of writing a converted copy, because GitHub Pages runs no step of ours. The IT Alphabet has a drawn cover, because the painted one was never made.

## Consequences

**Positive**

- Every agency has a front door on this site, and every published page is in the site search and the sitemap.
- A new desk is one registry row, one page, one stylesheet, one banner and one menu entry, and the harness names whichever is missing.
- Pages outside the agencies load one stylesheet and one script fewer.

**Negative**

- The site grows from 779 built pages to 900. In the same container the Jekyll build went from 66 seconds to between 89 and 92. GitHub Pages' limit is 10 minutes.
- The desk's skin is set by a script, so a reader without JavaScript sees the site's own skin under the desk's stylesheet. A per-page `theme_skin` in the theme would remove the script.
- zer0-CMS's tests read the pages of `agencies/drsai` and `agencies/irony-works` at this repository's default branch. They need the change made for Wargames when this merges.
- The old sites' configuration and theme files stay in the back offices and build nothing.

## Alternatives considered

- **Department directories** (`agencies/<department>/<agency>/`). Not chosen: it changes 23 registered paths that zer0-CMS uses, for a grouping no reader would see.
- **A theme per agency through `theme_design` or a local layout.** Not chosen: the theme ships its designs as a closed set, and a local layout is not in the CI build and would have to track the theme.
- **Publishing the networks too.** Not chosen: both are still written in their own organizations, so the same pages would exist on two sites. ADR 0003 also asks for their build time to be measured first.

## Left to the maintainer

- When the two networks' write side moves here, and `year-of-ai/2005`, whose repository is archived but whose site is still served.
- Whether constitution § 1 should name the agencies.

## Supersedes / Superseded by

- Supersedes: decision 6 of [ADR 0003](0003-agencies-as-collections.md) (`user_overrides`)
- Superseded by: none
