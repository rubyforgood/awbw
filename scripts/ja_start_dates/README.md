# Job affiliation start dates — one-off console scripts (PR #3075)

PR #3075 makes a job affiliation (JA) from a registration start on the day the person signed up
(ADR-0012 D6), and makes imports store that sign-up day at midnight Pacific. These scripts bring
the records created before the change in line. New records follow the rule on their own.

## How to run

Prod Rails console. Paste each **whole file** at once — each is one `eval` of a quoted heredoc.

1. Paste as-is (`DRY_RUN = true`) and read the report. Nothing is written.
2. Set `DRY_RUN = false` and paste again. One transaction per script.

Re-running any script is a no-op. "already initialized constant" warnings on a re-paste are harmless.
Every write is credited to the import user (App settings → Default people).

They can run before #3075 deploys — each carries its own date rule. Until it deploys, imports
and registrations keep saving the old way, so **rerun 1 and then 3 after the deploy** (both
report zero changes if nothing new came in).

## Order

| # | Script | Must come after |
|---|---|---|
| 1 | `retime_imported_registrations.rb` | — |
| 2 | `link_old_jas_to_registrations.rb` | — |
| 3 | `ja_start_dates_from_registration.rb` | 1 and 2 — 3 refuses while midnight-UTC times remain |

## Why each one

### 1. `retime_imported_registrations.rb`

Imports stored a sign-up day as midnight UTC — 4–5pm the day before in Pacific. Anything that
reads the day in Pacific (the importer's own JA dating, `EventRegistration#registered_on`, the
Pacific times in staff emails) saw the day before. Imports now store midnight Pacific; this moves
the existing ones there.

On prod (2026-11-29) 163 registrations carry a midnight-UTC sign-up, none a survey or certificate
time: 151 that `fm:on_demand_2026` created on the 2026 on-demand training, and 12 on the March 2026
training.

The ticket shows the same day before and after: midnight Pacific is 07:00 or 08:00 UTC that day.
Only an import writes exactly 00:00:00.000000, so nothing else is touched.

Check in the dry run: the count per column.

### 2. `link_old_jas_to_registrations.rb`

A JA records the registration that made it (`affiliations.event_registration_id`) only since
Aug 14, 2026 (PR #2194). JAs that registering or linking an org made before then — since June 21,
2026 (PR #1809) — have no link, so step 3 can't find them. Every registration path has linked the JA
it makes since Aug 14, imports included.

Once linked, a JA counts as "Made by a training" on the affiliations index. The "Trained at"
filter already finds it through the registration's linked organizations, and attendance and
transfers act on facilitator affiliations only, so the link changes nothing else.

The script links a JA when it was created within 10 minutes of the person registering or of an
admin linking that org — both write the JA in the same request. It checks every unlinked JA;
since Aug 14 a later unlinked JA rarely matches.

Check in the dry run: "matches several registrations" — staff pick those by hand.

### 3. `ja_start_dates_from_registration.rb`

Until #3075, a JA from a registration was left with no start date. It read "Dates not recorded"
and didn't count toward "Affiliated since". This gives every linked JA with no start the day the
person signed up. A transferred registration uses the first registration's day.

What changes for staff:

- A JA row reads "Since <month>" instead of "Dates not recorded".
- Organization and person "Affiliated since" can move a few weeks earlier (registration comes
  before training). "Facilitators since" and program status read facilitator affiliations only
  and don't change.
- The grey "Affiliated since" note on edit pages appears when that month differs from the
  facilitator month.
- An org's stored start date follows its earliest affiliation; it's only a fallback for an
  "Affiliated since" with no dated affiliations, so nothing visible.

Check in the dry run: "Org start dates that move", and anything skipped as ending before the
sign-up day.

### Also: `story_import_ja_start_dates.rb` (any time, on its own)

Since Oct 30, 2026 (PR #2918) a story import adds the author's JA, with no start date. #3075 dates
new ones from the sheet's publish date — the story's submission date, which the importer stores as
the story's created_at. This dates the earlier ones the same way.

A JA counts as the import's when it was created within 2 minutes of a story's create event whose
author or co-author is that person at that organization; the importer writes both in one request.
A story with no publish date carries the import time, so its JA is left blank and listed.

Check in the dry run: "the story has no publish date".

## Audit

Up to 100 changed JAs → one change-log event each. More, and for the registration re-time (change
logs skip `created_at`) → one `autochange.*` summary event listing every change.
