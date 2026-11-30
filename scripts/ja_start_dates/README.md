# Job affiliation start dates — one-off console scripts (PR #3075)

PR #3075 makes a job affiliation (JA) from a registration start on the day the person signed up
(ADR-0012 D6), and fixes two imports that stored that sign-up day wrong. These scripts bring the
records created before the change in line. New records follow the rule on their own.

## How to run

Prod Rails console. Paste each **whole file** at once — each is one `eval` of a quoted heredoc.

1. Paste as-is (`DRY_RUN = true`) and read the report. Nothing is written.
2. Set `DRY_RUN = false` and paste again. One transaction per script.

Re-running any script is a no-op. "already initialized constant" warnings on a re-paste are harmless.
Every write is credited to the import user (App settings → Default people).

They can run before #3075 deploys — each carries its own date rule. Until it deploys, imports
and registrations keep saving the old way, so **rerun 2 and then 4 after the deploy** (both
report zero changes if nothing new came in). Don't rerun `fm:on_demand_2026` before the deploy.

## Order

| # | Script | Must come after |
|---|---|---|
| 1 | `fix_on_demand_2026_sign_up_times.rb` | — |
| 2 | `retime_imported_registrations.rb` | 1 — 2 keeps the stored day, so 1 corrects the day first |
| 3 | `link_old_jas_to_registrations.rb` | — |
| 4 | `ja_start_dates_from_registration.rb` | 2 and 3 — 4 refuses while midnight-UTC times remain |

## Why each one

### 1. `fix_on_demand_2026_sign_up_times.rb`

`fm:on_demand_2026` set each new registration's sign-up time from FileMaker's DateEntered with
`Time.zone.parse`, which reads dates day-first and as UTC. FileMaker writes them month-first:

- Day 12 or under: month and day swapped ("3/4/2026" saved as April 3).
- Day past 12: the parse failed, so the registration got the import time as its sign-up.

The sign-up time is what the ticket's "Registered on", invoices and receipts, the registrations
index's registration-date filter and sort, and (step 4) the JA's start all read. This resets it
to DateEntered in Pacific.

The task's change logs were never saved, so the script tells its registrations apart by the
wrong time it left: a time equal to the old misreading, or the import day with no registration
form submission. A portal sign-up the task only coded is left alone.

Check in the dry run: "import-day time but has a form submission" — decide those by hand.

### 2. `retime_imported_registrations.rb`

The CSV attendance importer stored RegisteredOn, PostSurveyCompleted and CertificateSent as
midnight UTC — 4–5pm the day before in Pacific. Anything that reads the day in Pacific (the
importer's own JA dating, `EventRegistration#registered_on`, the Pacific times in staff emails)
saw the day before. The importer now stores midnight Pacific; this moves the existing ones there.

The ticket shows the same day before and after: midnight Pacific is 07:00 or 08:00 UTC that day.
Only an import writes exactly 00:00:00.000000, so nothing else is touched.

Check in the dry run: the count per column.

### 3. `link_old_jas_to_registrations.rb`

A JA records the registration that made it (`affiliations.event_registration_id`) only since
Aug 14, 2026 (PR #2194). JAs that registering or linking an org made before then — since June 21,
2026 (PR #1809) — have no link, so step 4 can't find them. Linking them also puts them under
"Made by a training" and the trained-at filter on the affiliations index, like newer ones.
Reconciliation and transfers move facilitator affiliations only, so the link changes nothing else.

The script links a JA when it was created within 10 minutes of the person registering or of an
admin linking that org — both write the JA in the same request. It checks every unlinked JA:
since Aug 14 a registration links what it makes, so a later unlinked JA rarely matches.

Check in the dry run: "matches several registrations" — staff pick those by hand.

### 4. `ja_start_dates_from_registration.rb`

Until #3075, a JA from a registration was left with no start date. It read "Dates not recorded"
and didn't count toward "Affiliated since". This gives every linked JA with no start the day the
person signed up. A transferred registration uses the first registration's day.

What changes for staff:

- Organization and person "Affiliated since" can move a few weeks earlier (registration comes
  before training). "Facilitators since" and program status read facilitator affiliations only
  and don't change.
- The grey "Affiliated since" note on edit pages appears when that month differs from the
  facilitator month.
- An org's stored start date follows its earliest affiliation; it's only a fallback for a
  "Affiliated since" with no dated affiliations, so nothing visible.

Check in the dry run: "Org start dates that move", and anything skipped as ending before the
sign-up day.

## Audit

Up to 100 changed JAs → one change-log event each. More, and for the registration time fixes
(change logs skip `created_at`) → one `autochange.*` summary event listing every change.
