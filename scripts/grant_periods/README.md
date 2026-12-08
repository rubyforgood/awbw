# Grant periods — fold yearly grants (one-off console script)

Grants that were really repeat rounds of one grant (a year in the name) fold into one grant with
several periods.

## How to run

On the prod app server:

```
bin/rails runner scripts/grant_periods/fold_yearly_grants.rb                                      # dry run
DRY_RUN=false CREDIT_EMAIL=you@example.org bin/rails runner scripts/grant_periods/fold_yearly_grants.rb   # one transaction
```

## What it does

- `FOLDS` names each kept grant, the grants folded into it, and the kept grant's name.
- `ModelDeduper` moves the folded grants' periods (and their scholarships), comments, tags and
  history onto the kept grant.
- Each folded grant's name, and any filled-in description, terms or flags that differ from the kept grant's,
  are saved as a "Folded grant" comment on the kept grant before the emptied row is deleted.
- A fold is skipped when its grants have different funders or one has no period.
- Every change is logged in Ahoy (a deleted grant's `destroy.grant` event keeps a snapshot of its
  attributes) and credited to the import user, or to the user `CREDIT_EMAIL` names.

## Afterwards

- A follow-up migration drops `grants.amount_cents`, `grants.funds_received_on`,
  `grants.funds_allocation_deadline` and `scholarships.grant_id`, and the models' `ignored_columns`.
- Remove this folder once it has run, like earlier one-off scripts.
