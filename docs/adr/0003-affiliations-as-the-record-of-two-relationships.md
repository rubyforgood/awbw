# ADR-0003 — Affiliations record two relationships, and only one of them is the art program

- **Status:** Accepted
- **Date:** 2026-08-19
- **Revised:** 2026-08-24 — D6a reversed in part (reconciliation reopens an ending it
  applied for the same training, instead of always adding a second row)
- **Revised:** 2026-11-29 — the "Reconcile affiliations" bulk page and its services
  (`ReconcileEvent`, `ReconcilePerson`) were removed. Admins now end or delete a
  no-show's facilitator affiliation by hand; the D6 rules still describe the right
  outcome. Transfers (D6d) and on-demand attendance (D6e) still run automatically.
- **Revised:** 2026-11-30 — D1: a job affiliation starts the day we first learn of the job,
  instead of carrying no start date (PR #3075).
- **Extends:** [ADR-0001](0001-organization-affiliation-and-program-status.md) (supersedes its
  "Active affiliation" vocabulary entry — see D2 below)

## Context

ADR-0001 pinned how program status is computed. It left two things implicit that
have since caused real bugs:

1. **`affiliations` carries two different relationships in one table**, and only
   one of them says anything about the art program. Code that reads "the person's
   affiliations with this org" without saying which kind it means has been wrong
   more than once.
2. **Two different questions get asked of the same rows** — "what was true on
   date X" and "what is true now" — and they need different inputs. ADR-0001
   described `inactive` as a cache of the dates, which made the two look
   interchangeable. They aren't, and reconciliation broke the distinction: ending
   a no-show's affiliation retroactively changed an organization's program status
   at trainings years earlier.

This ADR names the two relationships, splits the two questions, and writes down
what has to be true for the annual grant figures to be trustworthy.

## Decisions

### D1 — One table, two relationships

An `Affiliation` is a Person ↔ Organization link. Its kind (the `type` column, `job` or
`facilitator`, since #3076) decides which of two relationships it records, and they are not
interchangeable. The title is only a label:

- **Job affiliation** — the role the person holds at the org ("Counselor",
  "Program Director", "Lead Facilitator"). It answers *who this person is to this
  organization*. Its start is only what someone actually tells us — we rarely know
  when they took the job, so nothing stamps one (decided 2026-11-30, replacing the
  2026-11-28 rule that dated it to the first word of the job):
  - **Registration, admin org linking, attendance, attendance import, story import**
    — the job is added with a blank start, and a blank start on a held job stays blank.
  - **An approved "Add a new affiliation" request** — its proposed start, else blank.
    When the request also ends jobs they left, the new job starts the day after those
    end (the proposed start, else the approval day), so old and new never overlap.
  - **Hand entry** — the start field opens blank.
  - **A blank start shows when the row was added.** The editors show the affiliation's
    own `created_at` (today for an unsaved row) in grey inside the empty field, as
    "Added 12/23/23" (`AffiliationDecorator#start_placeholder_label`). It's the day
    the row reached the portal, not a guess at the start, so it isn't labelled an
    estimate. Display only — never saved, and nothing that reads `start_date` sees it.
- **Facilitator affiliation** — `type` `facilitator` (`Affiliation#facilitator?` and the
  `.facilitators` scope). It carries no title; screens show it as "Facilitator". It
  answers *this organization was running an art program, staffed by this person,
  over this period.* It is dated to the training that conferred it (ADR-0001 D8).

**Only the facilitator affiliation feeds program status.** A job affiliation never
makes an org active, never makes it Ongoing, and is never touched by
reconciliation. One person can hold both at the same org at the same time, and
normally does — a "Lead Facilitator" job affiliation plus a facilitator one (`AffiliationServices::CreateFromRegistration`).

**Being a facilitator is conferred by a training, not by attending an event.** Only
an attended `facilitator_training` registration mints a facilitator affiliation; other
org-linked registrations mint the job affiliation alone.

### D2 — `inactive` is an override, not a cache

ADR-0001 called `inactive` "a cached column derived from the dates on save," so
that "active" reduced to the dates. **That is no longer true.** `inactive` is now
an independent flag that can end an affiliation the dates still read as current:

- It is still **derived** from the dates when no one says otherwise
  (`set_inactive_from_dates`).
- An **explicit** assignment wins — `Affiliation#inactive_supplied` marks that a
  caller supplied the value deliberately, so a later edit to an unrelated date
  can't quietly undo it.

Why it has to exist: a one-day training that starts and ends today produces an
affiliation whose end date is today, and `end_date >= today` reads as active. Without
the flag a no-show would keep facilitator status for the rest of the day. The
standalone affiliation editor exposes the same flag so an admin can end a row
effective now without inventing a false end date.

### D2a — Provenance is `event_registration_id`, and there is no `event_id`

An affiliation links to the **registration** that minted it
(`affiliations.event_registration_id`, nullable, `on_delete: :nullify`). There is
deliberately **no `event_id`** — the event is reachable only through the
registration.

What the FK does and does not mean:

- **It is the auto-vs-manual gate.** `NULL` means hand-entered or historical;
  present means the registration flow created this row. `ReconcilePerson`'s
  `include_unowned:` switches on exactly this, and D6's "the row this training
  minted" is `affiliation.event_registration&.event_id == event.id`.
- **It is NOT the completion signal.** Creation dedupes, so one affiliation can be
  backed by several training registrations while the FK records only the *creating*
  one. Reading completion off `affiliation.event_registration.attended?` would end a
  returning facilitator whose first training was a no-show but who attended a later
  one. Completion is a query across **all** of the person's facilitator-training
  registrations for that org (`ReconcilePerson#completed_training?`).
- **It is scoped to the current org.** Repointing an affiliation at a different
  organization nulls it (`reset_org_scoped_links_on_org_change`), because the minting
  registration no longer applies. Invariant: **FK present ⟺ this row was auto-minted
  for its current organization.**
- **It says nothing about the kind of relationship.** Both kinds of row (D1) carry
  it — a job affiliation minted by a non-training registration has a registration
  whose event is not a facilitator training. `event_registration.event.facilitator_training?`
  must be checked, never assumed.

Two consequences worth knowing:

- **Provenance is lossy by design.** `EventRegistration has_many :affiliations,
  dependent: :nullify` and the FK is `on_delete: :nullify`, so deleting a
  registration leaves its affiliations standing with a `NULL` link. An auto-minted
  row silently becomes indistinguishable from a hand-entered one, and the default
  `include_unowned: false` gate will then spare it. That is the safe direction to
  fail, but it means the gate is a floor, not a guarantee.
- **The reverse lookup is cheap.** `index_affiliations_on_event_registration_id`
  means "which affiliations did this registration mint" is an indexed read, which is
  what lets the affiliation edit page show its minting event inline
  (`Analytics::AffiliationTimeline`).

### D3 — Two questions, two inputs

| Question | Anchored on | Reads |
|---|---|---|
| **Historical** — "what was true on date X" | an explicit date | **dates only** |
| **Current** — "what is true now" | now | **dates *and* the `inactive` flag** |

- Historical: `FacilitatorProgramStatus` (New / Ongoing / Reinstated) and the
  `Affiliation.active_by_date_on(date)` scope. They deliberately ignore `inactive`,
  because the flag describes *now* and a historical answer must not move when
  someone's status changes later.
- Current: `Affiliation#active?`, the `.active` / `.active_or_pending` scopes, and
  `OrganizationDecorator#organization_status_bucket`.

**The corollary that cost us a bug:** because historical readers ignore the flag,
they can only be kept honest by writing **truthful dates**. See D6.

### D4 — The organization's current status: Active / Formerly active / Never active

Derived purely from facilitator affiliations
(`OrganizationDecorator#organization_status_bucket`, ADR-0001 D3):

- any **active** facilitator affiliation → **Active**
- facilitator affiliation(s) but **all ended** → **Formerly active**
- **no** facilitator affiliation → **Never active**

**Formerly active is a subset of "not active."** The index filter treats it that
way (`Organization.program_status(:formerly_or_never)`), and any UI offering an
active/inactive choice must fold Formerly active and Never active under inactive
while still showing them apart — "used to run a program" and "never ran one" are
different facts about an org and only one of them is a lapse worth chasing.

The in-memory bucket and the SQL scope must agree; they are two spellings of one
rule and are tested against each other.

**The stored `organization_status` column is not an independent input.** It is
maintained *from* the affiliations (`sync_organization_status_with_affiliations`)
and is not consulted when computing the bucket (ADR-0001 D3/D3a). An org is active
because someone is facilitating there, not because a column says so.

### D5 — The anchor date, and what it's for

Program status is one value per **(organization, anchor date)**. In event context
the anchor is the event's `start_date`; with no event in view it falls back to
January 1 of the current year (ADR-0001 D7).

These figures back grant applications, so the property that matters is
**stability**: asking the same question about the same past date must give the same
answer forever, no matter what has happened to the people involved since. Two
consequences:

- Any anchor is legitimate, not just event dates. Comparing **Jan 1 vs Dec 31** of
  a year is a supported use — it's how "what moved this year" gets answered.
- Any write that changes an affiliation's dates is a write to the historical
  record. It must be justified against D6.

### D6 — Delete what the training assumed; leave what was conferred earlier

When someone doesn't complete a training, what reconciliation does to their
facilitator affiliation depends on what that row represents:

- **The row this training minted** (owned by an `event_registration` for this
  event) — **deleted**. It recorded an *assumption* that the person would become a
  facilitator on the training date. They didn't, so there is no period to preserve
  and nothing is lost by removing it. It never counted as prior history anyway
  (ADR-0001 D5/D8 use a strict `<`), so no anchored verdict moves.
- **Any older row** — hand-entered, minted by an earlier training, or of unknown
  origin — **left alone**. **Revised 2026-11-29:** this bullet used to end it the day
  before the training. But the row was conferred before this training, and attending
  again is something a facilitator chooses to do, not something they have to do to
  stay one — so not attending says nothing about whether they still facilitate.
  Ending a row is a staff decision, made on the person's edit page. A row minted by
  another training is that training's to settle when it's reconciled.
- **The row this training minted, when the person attended *part* of it**
  (`incomplete_attendance`) — **deleted**, like a no-show. **Revised 2026-11-29:** this
  bullet used to end the row to keep it on the record. Only an attended training
  confers facilitation (D6e), so a partial attendance never creates a row in the first
  place; the partial attendance itself is recorded on the registration (its status and
  day-by-day sign-ins), not on an affiliation. A minted row reaching this bullet was
  created at registration before D6e, and deleting it leaves the same record a partial
  attendance leaves today. The org still appears normally *at that training*, because
  `incomplete_attendance` is an active registration status.

**Endings applied before 2026-11-29 stay** (no backfill). Reconciliation then ended
an older row the day before the training (never before the row's own start), the
convention `AffiliationServices::EndOtherOrganizations` still uses
([ADR-0002](0002-org-linking-flows-and-agreement-scenarios.md) D4). D6a still
recognises those endings, so correcting the person's attendance to attended reopens
the row.

**What a deletion costs:** the row's comments go with it, so the "why" D6b records
survives only for ended rows. The deletion itself is still on the record as a
`destroy.affiliation` Ahoy event carrying the full attribute snapshot.

The org's *current* bucket is expected to change — that's the point. Its *anchored*
verdicts are not.

### D6a — A real lapse is a new row; an ending we made ourselves is reopened

**Revised 2026-08-24.** The original D6a said there is no `:reactivate` action at
all. That went too far: it produced two facilitator affiliations for one
organization in a case where nothing had actually lapsed, and the second row
implied an engagement that never ended and restarted. The distinction below is the
one that matters, and only the second half of the original decision survives.

**The invariant this serves:** a person never holds two facilitator affiliations
for the same organization describing one unbroken engagement. A second row exists
only when the first one genuinely ended — independently of the training being
reconciled — and this is a second engagement.

Two endings look alike in the data and mean opposite things:

- **An ending reconciliation applied for *this* training.** The person was recorded
  as not having completed it, so we ended the row by inference. When their
  attendance is corrected — a roster filled in late, a no-show reversed — that
  inference is simply wrong. **Reopen the row** (`:reactivate` clears `end_date` and
  `inactive`). Nothing lapsed, so there is no gap to preserve and nothing to
  record with a second row; leaving the ending in place and minting one alongside
  would invent a break that never happened.
- **Any other ending** — an admin ended it, or an earlier training's reconciliation
  did. That records a real stretch that finished. **Leave it**, reason "Ended — a
  return is recorded as a new affiliation", and the return shows up as an ordinary
  `:create`. Reopening it would swallow the gap: `Jan 2023 – Jan 2024, Aug 2026`
  collapses to `Jan 2023`, and the organization retroactively reads Ongoing across
  years it was not running a program. The lapse is the fact the two rows exist to
  record — ADR-0001 D2 renders exactly that shape, and `CreateFromRegistration` has
  always minted a second row rather than extending an ended one.

**A reopen is tied to the training whose attendance changed, and only that one.**
Correcting the attendance for training A reopens the row A's reconciliation ended.
Attending a *later* training B while A's ending stands does not: the stretch really
did finish at A and restart at B, so B adds a row. Reconciling B never reaches back
into A's ending.

**Telling them apart takes two signals, both required.** The row's `end_date` is
exactly what reconciling this training wrote before 2026-11-29 (`legacy_end_date`), **and**
it carries a D6b reconciliation comment. The date alone is not enough — an admin who
happens to end a row the day before a training must not have it silently reopened —
and the comment alone is not enough, because an earlier training's reconciliation
leaves the same topic behind on a row that really did lapse.

When the reopen applies, no `:create` is proposed for that person and organization.
The two are mutually exclusive by construction, which is what keeps the invariant
from depending on the admin picking the right button.

**The admin can still overrule it.** A reopen row offers three outcomes: reopen it
(the default), create a new one alongside instead, or leave it inactive. The
correction-versus-second-engagement call is a judgement about what really happened,
and the data cannot always settle it.

This remains the mirror of D6. D6 stops an ending from reaching too far back; D6a
stops a reactivation from reaching too far forward — but only reaching past an
ending that actually meant something.

### D6b — The reason a row changed lives in its comments

Reconciliation writes a comment on the affiliation it reopens or creates (and, before
2026-11-29, ended), topic
`"Reconciliation"` (`ReconcilePerson::COMMENT_TOPIC`), naming the event and what it
did. No dedicated `inactive_reason` column: the affiliation editor and its history
already surface comments, and the topic is enough of a handle for the one place that
needs to branch on it — telling a row reconciliation ended from one an admin ended,
so the page stops labelling both "didn't attend".

The limit is that a **deleted** row takes its comments with it (D6), so for those
the trail is the `destroy.affiliation` Ahoy event and its attribute snapshot.

### D6c — `registered` is a gap in the record, not an outcome

After the event, a registration still marked `registered` means nobody filled the
roster in. `EventRegistration#attendance_recorded?` deliberately excludes it — only
`attended`, `incomplete_attendance` and `no_show` count as outcomes.

Reconciliation therefore **does nothing** to those rows and lists them under
"Attendance never recorded — set an outcome first". Deleting an affiliation because
the roster is blank would be acting on missing data, and the deletion is not
reversible. Cancelled and transferred-out are different: those are decisions
somebody made.

For `incomplete_attendance` the page shows the sign-in sheet day by day
(`Event#event_dates` × `EventRegistration#attendance_entries_on`). "Incomplete" is a
judgement someone recorded, and the logged times are the evidence behind it — an
admin deciding whether to delete a facilitator affiliation should see which days
were missed without leaving the page.

### D6d — A transfer moves the affiliation; it does not end it

Transferring to another event isn't a failure to complete one — the person is still
going to train, somewhere else. So the affiliation **follows them**: its start date
becomes the destination event's, and its `event_registration_id` re-points at the
destination registration.

Re-pointing the provenance is not cosmetic. The FK is the auto-vs-manual gate
(D2a), so a row dated to the destination event but still pointing at the source
registration would not be recognised as "the row this training minted" when the
destination is reconciled — it would be treated as an older row and left in place.

It happens **when the transfer is recorded** (`AffiliationServices::FollowTransfer`,
called from `EventRegistrationsController#process_transfer`), not at reconcile time —
there is no decision for an admin to make, so the reconcile page only lists a
transferred-out registration with why it was left alone. (It was first built as a
"Move to the new event" reconcile option; moved to transfer time in PR #3002.)

The rules:

- **Which row moves** — the open facilitator affiliation (no end date, not flagged
  inactive) **the transferring registration created**. An older or hand-entered row
  records facilitation that already happened; re-dating it would erase those years,
  so it stays put. An already-ended row is a finished stretch and stays put too.
- **Only to a facilitator training, only for a linked organization.** A non-training
  destination confers no facilitation, and re-dating an organization's row to a
  training about another one would assert something false. Both are reported on the
  reconcile page for an admin to handle by hand.
- **No destination recorded yet** (`transfer_destination_pending?`) — nothing moves
  until one is; reported meanwhile.
- **Chained transfers.** A→B→C collapses when the second transfer is made (C points
  straight at A and B is dropped), so B's row moves on to C before B is destroyed. A
  row A still holds also moves.
- **Re-pointing or undoing** a transfer gives back only rows a transfer moved — found
  by the system comment (topic "Transfer") the move leaves, so a destination
  registration that existed beforehand keeps the row it created for itself. Undoing
  re-dates the row to the source training.
- **Transfers recorded before the move existed** left their row behind; the reconcile
  page flags it for an admin to update by hand (no backfill).

This is deliberately *not* one of `LinkSubmittedOrganization::SCENARIOS`. Those
describe what kind of linking is happening; a transfer moves an existing row, with
nothing being linked.

### D6e — A training's facilitator affiliation is created when the person is marked attended

Registering confers nothing: submission and org linking create only the job
affiliation. The facilitator affiliation is created when the registration is marked
**attended** (`AffiliationServices::FollowAttendance`, run by `EventRegistration`'s
status change), once per organization linked to the registration. An organization
linked after attendance gets its row from the linking (`CreateFromRegistration`).

- **Tied to the registration, dated to the training's first day** (`Event#facilitator_start_on`).
  A live training has one date everyone trains on; an on-demand one runs all year, so
  its row starts the day they're marked attended, kept within the event's dates.
- **A row the retired reconcile page ended for this training** (before 2026-11-29) is
  reopened instead (D6a) — no second row for one unbroken engagement.
- **A transferred-in registration** takes over the open row left on the registration
  it was transferred from (D6d's move, applied late).
- **Taken out of attended** — every facilitator affiliation tied to this registration is
  deleted, as is an open one left on the registration it was transferred from at an
  organization this one links (the rows the move above takes over). Each existed only
  because of the attendance. This covers `incomplete_attendance` too: part of a
  training confers nothing.
  - **Another attended training at that organization ran while the row was open** —
    the row is handed to it instead: re-tied to that registration and re-dated to its
    start, end date kept. That training created no row of its own only because this
    one already existed. The earliest such training wins; one that ran before the row
    started (a separate, earlier engagement) doesn't count.
  - **A row marking attended reopened** stays open: it was conferred before this
    training, and not attending one doesn't end it (D6).
  - **A row they held before that the attendance import tied here** (ADR-0012 D7) is
    kept and untied, for the same reason. The import marks it (topic "Already a
    facilitator", with its old start date), since tying it re-dated it to this training.
- **Transferred out** — keeps the row; D6d moves it.
- **A typed job title of exactly "Facilitator"** counts as no title: the job affiliation
  is untitled — the facilitator affiliation is its own type, conferred by attendance.
- **A form that names the org without a position** still creates an untitled job
  affiliation; a later position titles it rather than adding a second job.
- **Rows created at registration before this rule** — none remain. Every FA tied to a
  training registration not marked attended was checked on 2026-11-29 and, as this
  shipped, deleted (test data, no-shows, unfinished on-demand) or its registration marked
  attended (on-demand completers, from Talent LMS). Scenario F covers one turning up anyway.

Creating or moving a row leaves a system comment (topic "Attendance"). Only attendance and a
`reinstatement` submission confer it: a reinstatement confers on arrival and on linking, and an
on-demand agreement with no registration to attend confers nothing.

#### Scenarios

What a person's facilitator rows at one organization look like before, after marking
the registration attended, and after taking that back. Locked by
`spec/services/affiliation_services/follow_attendance_spec.rb`.

| | Same org, before marking attended | Marked attended | Taken back |
|---|---|---|---|
| A | Nothing | New row, tied here, dated to the training | Deleted |
| B | An active row (hand-entered or from an earlier training) | No new row | Untouched |
| B2 | Same, then the attendance import ties it here (ADR-0012 D7) | Tied here, re-dated | Kept, untied |
| C | A row that ended earlier (a real lapse) | A new, second row | New row deleted; the ended one kept |
| D | A row reconciliation ended for **this** training (before 2026-11-29) | Reopened, no new row | Stays open |
| E | A row reconciliation ended for an **earlier** training (before 2026-11-29) | A new row | New row deleted; the ended one kept |
| F | A row created at registration before this rule | Kept as is | Deleted |
| G | A pre-rule row reconciliation ended for a partial attendance | Reopened | Deleted — part of a training confers nothing |
| H | Two organizations linked | One row per organization | Each deleted |
| I | A row at an organization this registration doesn't link | Untouched | Untouched |
| J | Attended → cancelled → attended | — | Deleted, then created again |
| K | Another attended training there, run while this row was open | — | Handed to that training, re-dated to its start |
| L | Another attended training there, run before this row started | — | Deleted; the older engagement isn't revived |

**Known gaps, left as is.** Each needs a combination of staff edits and attendance
changes rare enough that guarding it would cost more than fixing it by hand:

- **A reopen beside a newer row** (D) — reopening doesn't check for an active row staff
  added since, so the person can hold two.
- **A hand-ended row overlapping the training** (C) — a row staff ended after the
  training's start still gets a new row beside it, so the two overlap.
- **A pre-rule row dated to a later training** (B) — it blocks a new row, so the
  organization's "Facilitators since" reads from the later training.

### D7 — What has to be tested

The arithmetic is what the grant figures rest on, so it is covered directly rather
than inferred from the single-affiliation cases
(`spec/services/facilitator_program_status_math_spec.rb`):

1. **Several people at one anchor** — one person still facilitating keeps the org
   Ongoing however many others have left; Reinstated requires *every* earlier
   person to have ended; people arriving *at* the training don't rescue a lapsed
   program; non-facilitator titles never count.
2. **One organization at several anchors** — Jan 1 vs Dec 31 of the same year in
   both directions (a program starting mid-year, a program lapsing mid-year), and
   a full new → ongoing → reinstated → ongoing walk across a lapse and a return.
3. **Stability** — a past anchor keeps its verdict after the program later ends.
4. **Both questions on the same org** — Ongoing at a past training while Formerly
   active today, and vice versa.
5. **The bucket agrees with the SQL scope** the index filter uses.
6. **Reconciliation doesn't move an anchored verdict** — D6: the minted row is
   deleted; an older row ended the day before the training (before 2026-11-29) leaves
   every earlier anchor intact.
7. **`registered` after the event is reported, never acted on** — D6c, asserted on
   both the plan's reason and that the row survives.
8. **A transfer moves the row rather than ending it** — D6d: recording the transfer
   re-dates and re-points the row the registration created, older and ended rows stay
   put, a collapsing chain carries the row on, undoing moves it back, and reconcile
   reports a pending, non-training, or differently-linked destination.
9. **A return after a real lapse adds a row and leaves the lapse intact** — D6a,
   asserted on both the row count and the mid-gap verdict.
10. **A corrected no-show reopens the row this training ended, and adds nothing** —
    D6a, asserted by reconciling twice across the attendance change: the row count
    must not move, and the row must come back active. Paired with a row an admin
    ended on the same date, which must NOT reopen.

Adding a rule here means adding a case there.

## Notes / open items

- **Data repaired to the D1 start rule, 2026-11-29 to 2026-11-30.** Imported sign-up times
  moved to midnight Pacific; job affiliations a registration made before it recorded the
  link (Aug 14, 2026) linked to it; registration- and story-made job affiliations dated;
  on-demand 2026 registrations staff re-entered in the portal re-dated to FileMaker's
  entry date. The one-off console scripts (#3075) were removed once they had run.

- **`inactive_reason` is not yet modelled.** Nothing records *why* an affiliation
  ended — an admin's manual end date, a reconciliation after a no-show, or a
  derivation from the dates. Worth adding as a plain string column constrained by a
  constant if the distinction ever needs to be surfaced or filtered; deliberately
  deferred until there's a reader for it.
- **The public reader says "by date".** `Affiliation.active_by_date_on(date)` names
  the input that separates it from the current-state `active?` / `.active`, and asks
  whether **one affiliation's own period** covered that date. The organization-level
  questions are built on top (D4 for now, `FacilitatorProgramStatus` for a date).
  Anything new answering "as of a date" should follow the same convention.
  `FacilitatorProgramStatus` keeps its own `active_on_anchor` — it is private to a
  file upstream edits often, and renaming it there bought a recurring rebase
  conflict for no call-site clarity.
- **ADR-0001's vocabulary entry for "Active affiliation" is superseded by D2**, and
  its note that an affiliation is "not tied to any event" is superseded by D2a — it
  is tied to a *registration*, which is not the same thing.
