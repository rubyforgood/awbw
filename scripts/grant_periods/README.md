# Grant periods — one-off console script (PR #3080)

PR #3080 moves a grant's money onto grant periods: a grant holds its funder, name and terms;
each period holds one award's amount, dates and its own copy of the terms; scholarships draw
from a period. The migration only adds the new table and `scholarships.grant_period_id`. This
script moves the existing data across.

## How to run

Right after the deploy, on the prod app server:

```
bin/rails runner scripts/grant_periods/backfill_grant_periods.rb                 # dry run, prints the report
DRY_RUN=false bin/rails runner scripts/grant_periods/backfill_grant_periods.rb   # one transaction
```

The logic lives in `GrantPeriodBackfill` (with a spec). Re-running is a no-op. Writes are credited to
the import user (App settings → Default people).

## What it does

- Every grant with no period gets one holding its amount, received date, allocation deadline,
  eligibility criteria and tasks (read from the old `grants` columns with SQL).
- Every scholarship with a `grant_id` and no period moves to its grant's new period.
- A grant that already has a period — added by hand after the deploy — is left alone, and its
  unlinked scholarships are listed "for a look" instead of guessed.

Until it runs, grants show no money and their scholarships show no grant.

## Afterwards

- Fold grants that were really the yearly rounds of one grant (the year-in-the-name ones) with
  `fold_yearly_grants.rb` (dry run by default, `DRY_RUN=false` to write). `FOLDS` names each kept
  grant, the grants folded into it, and its new year-free name. `ModelDeduper` moves the folded
  grants' periods, comments, tags and history onto the kept grant. Each folded grant's name and any
  description, terms or flags that differ from the kept grant's are saved as a "Folded grant"
  comment on the kept grant before the emptied row is deleted. A fold is skipped when its grants
  have different funders or one has no period yet. Every change is logged in Ahoy (a deleted
  grant's `destroy.grant` event keeps a snapshot of its attributes) and credited to the import user,
  or to the user `CREDIT_EMAIL` names.
- A follow-up migration drops `grants.amount_cents`, `grants.funds_received_on`,
  `grants.funds_allocation_deadline` and `scholarships.grant_id`, and the models' `ignored_columns`.
- Remove this folder once it has run, like earlier one-off scripts.
