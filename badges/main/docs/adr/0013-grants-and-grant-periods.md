# ADR-0013 — Grants and grant periods

- **Status:** Accepted
- **Date:** 2026-12-08
- **Builds on:** [ADR-0005](0005-filemaker-code-archive-mapping.md) (FileMaker codes),
  [ADR-0012](0012-importing-event-attendance.md) D9a (scholarships)
- **PRs:** #3080 (periods), #3186 (FileMaker codes on periods), #3187 (comments, year-in-name confirm, old columns dropped)

## TL;DR

- **A grant is the funder's ongoing grant; each round of money is a grant period.**
- **Scholarships draw from a period**, never straight from a grant.
- **Grant names carry no year.** The year comes from each period.
- **A FileMaker funding row is one period.** FileMaker has no grant record.
- **Extra money is another period on the same grant**, not a new grant.
- **Period terms are public; admin notes are comments.**

## Context

Staff re-entered the same funder's grant every year with the year in its name ("Willmas
Foundation 2025/2026", "2027 Salser Scholarship"). Each year was its own grant, so one funder's
history was split across rows, and a mid-year top-up became a separate "overage" grant. Money,
dates and terms all sat on the grant row.

## Decisions

### D1 — Grant vs. period

- **A grant** holds the funder, the name, the description, the funder display name, the Legacy
  Circle flags, tags, and the current terms (eligibility criteria, tasks).
- **A grant period** holds one round of money: amount, start and end dates, the date the funds
  arrived, the allocation deadline, and its own copy of the terms.
  - A new period copies the grant's terms; editing the period's copy changes only that round.
  - A grant can have several periods in one year (a top-up, a second round).
- **Scholarships point at a period** (`scholarships.grant_period_id`). A period can't award more
  than its amount.
- The old grant money columns and `scholarships.grant_id` are dropped (#3187).

### D2 — No year in a grant's name

- The name is the grant across all its years; a period's label shows its year ("2025-26").
- Saving a name with a year in it holds the save once and asks to confirm, so a year is a
  deliberate choice.
- Grants that were really yearly rounds of one grant were folded into one grant on prod
  (2026-12-08, from the console). Each folded grant's name and differing details were kept as a
  "Folded grant" comment, and its deletion is in Ahoy as `destroy.grant` with a snapshot.

### D3 — Top-ups and overages

- **Money beyond a period's amount is a new period on the same grant**, not a new grant.
  ADR-0012's overflow step follows this.

### D4 — FileMaker

- FileMaker's `fm_fundings` table holds one row per round of money. It has no grant record
  linking a funder's rounds together.
- So **a FileMaker funding code (`F…`) belongs on a grant period**, never on a grant
  (`grant_periods.filemaker_code`, ADR-0005).
- FileMaker allocations (a program's share of a funding row) have no portal counterpart.
  A FileMaker participant seat with an allocation is the closer match to a scholarship.

### D5 — What's public

- A scholarship recipient's ticket shows the grant's funder display name and name, and the
  period's eligibility criteria and tasks.
- **Admin-only context goes in comments** on the grant or the period, never in the terms.

## Consequences

- One funder's history reads as one grant with its periods, newest first.
- Reports group by grant across years without matching names.
- Importing FileMaker funding history means creating periods, matched to grants by funder.
