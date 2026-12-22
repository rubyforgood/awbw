# ADR-0011 — Importing FileMaker affiliations, one table at a time

- **Status:** Accepted
- **Date:** 2026-11-13
- **Affiliation research:** 2026-11-24, into Personnel and people-to-organizations
- **Revised:** 2026-12-02 — import first, enrich next, dedupe after, in layers (below; supersedes round one's linking rules)

## TL;DR

- **The import runs in layers: import first, enrich next, dedupe after** (2026-12-02, below).
  All six layers are built; the steps to run them are in
  [Running the FileMaker affiliations import](../running-the-filemaker-affiliations-import.md).
- **Personnel rows become Facilitator affiliations (FAs)** (layers 1–2), and
  **people-to-organizations rows become job affiliations (JAs)**, never FAs (layer 3).
- **Rolodex cards enrich them** (layer 4): job titles, work addresses, agency contacts.
- **A separate dedupe folds each imported row into the portal one** for the same stretch
  (layer 5). Different stretches stay apart.
- **Each layer is its own task:** a dry run by default, a rerun skips finished rows, and every
  run saves a report. A row a layer can't place is skipped with its reason, for staff.
- **ADR-0008's `fm:import_affiliations` is retired and deleted** (decided 2026-11-14).
- Round one and round two below record the research and rules the layers were built from.
  Where they disagree with the revised plan, the revised plan wins.

## Revised plan — import first, enrich next, dedupe after, in layers (2026-12-02)

Round one as built (`fm:import_personnel`, #3004) decides, row by row, whether each Personnel
row is already in the portal before creating it. That reasoning, the end-date inference and
the creating all run in one pass, which is hard to review and hard to undo. Instead, each
layer below is its own small task and PR, runs dry first, reruns as a no-op, and saves a
report. Each one is mostly code round one already has, split out.

| Layer | Phase | Does | Code |
|---|---|---|---|
| 0 | Before | Org addresses: `fm:import_fm_org_data` | Already built (ADR-0008) |
| 1 | Import | Create an FA for every Personnel row that names one person and one org | Built: `fm:import_personnel` |
| 2 | Enrich | End each imported Inactive FA that has no end date | Built: `fm:end_imported_personnel` (`PersonnelEnd`) |
| 3 | Import, enrich | Create a JA for every people-to-organizations row, then end the "No longer with" ones | Built: `fm:import_people_to_orgs`, `fm:end_imported_people_to_orgs` |
| 4 | Enrich | Title jobs from each Rolodex card, land work addresses on the org and point affiliations at them, then mark each agency card's contact as primary | Built: `fm:title_jobs_from_rolodex`, `fm:primary_contacts_from_agency_cards`, `fm:link_work_addresses` |
| 5 | Dedupe | Merge each imported FA and JA into the portal one it duplicates | Built: `fm:dedupe_imported_personnel` (FAs), `fm:dedupe_imported_people_to_orgs` (JAs) |

- **0 — addresses first.** Affiliations point at an org address; layer 4 needs them there.
- **1 — create, don't reason.** Each row carries its `PrsnlRecID`. Start is `DateEntered`;
  Active stays open; Inactive is flagged inactive. Only a row that can't be placed (no person,
  no org, several of either, an unreadable date or status) is skipped, with its reason. No
  linking: a row the portal already holds becomes a second FA, which layer 5 folds. The one
  exception is an exact twin (same person, org, dates, status), which `Affiliation` refuses to
  save twice; the row's code joins it.
- **2 — ends right after 1.** Program status reads only dates, so an Inactive FA with no end
  counts as running until this runs. Same evidence order as round one: project close date,
  dated notes, a people-to-organizations "No longer with", the last workshop log, else
  December 31 of the start year. One comment names which.
- **3 — jobs, as layers 1 and 2 for people-to-organizations.** Every row becomes a JA, never
  an FA (round two's recommendation in Open questions). A "No longer with" row ends on the day
  FileMaker last saved it.
  - **Import** (`fm:import_people_to_orgs`): titled as written or untitled. No start date;
    `DateEntered` becomes `created_at` ("Added …"). A "No longer with" row is flagged inactive.
    An `OrgID` on several orgs is placed by the 2026-11-14 clues.
  - **Listed for staff, still imported:** rows with no Personnel row at that FileMaker
    organization, and open rows whose Rolodex card names another organization.
  - **End** (`fm:end_imported_people_to_orgs`): a flagged JA ends on the day the row was last
    saved (`ModificationTimeStamp`), and its comment says FileMaker never recorded the real day.
    "Left in 2016" ends there too, not on December 31, 2016.
  - **Undo:** `fm:undo_import_people_to_orgs RUN=…`. Layer 5 folds its JAs
    (`fm:dedupe_imported_people_to_orgs`).
- **4 — enrich before dedupe,** so the dedupe compares rows that carry everything FileMaker
  holds. Work addresses link each affiliation to one of its org's addresses; layers 1 and 3
  already link an org's only address when the affiliation is created. Rolodex titles matter
  most here: the JA dedupe matches on title. Decided 2026-12-02 (below, "Layer 4"); titles run
  first, so a job they make gets an address too.
- **5 — dedupe last, as its own pass.** Through the affiliation deduper, so notes and codes
  move to the survivor. A portal row a training or staff made keeps its own dates and address,
  fills either one it left blank from the folded row, and gains the FileMaker code. A pair it can't call is listed, not merged.
  - **Only one stretch folds into another.** ADR-0012 D7 says an ended FA is never deleted: it's
    the record of when someone facilitated. Merging two rows for the same stretch keeps that
    record in the survivor; two different stretches both stay.
  - **A JA folds into one with the same title, or into a titled one when it has none**
    (decided 2026-12-02), over the same stretch either way.
  - **A portal start on the 1st takes FileMaker's day in the same month** (decided
    2026-12-02). The 1st is a month-only placeholder, so a portal row starting 2021-05-01 that
    folds in one entered 2021-05-19 starts on the 19th; the fold comment notes the move. Any
    other portal start stays. **A portal end on the 1st works the same way** (decided
    2026-12-16): it matches FileMaker's end in that month, so the pair is the same stretch and
    folds, and the row ends on FileMaker's day. On production, 41 pairs recording one stretch
    twice were left apart because only the start was read this way.
- **An affiliation carries the code of every Personnel or people-to-orgs row that made it or set
  its dates** (decided 2026-12-16). A code can sit on two affiliations when one row made both: the
  older portal made a job and an FA from the same Personnel row, so both halves carry its `PS…`
  code. Rolodex, agency and org codes stay off affiliations — the person and org carry them — and
  no `P…` project code is added; the Personnel row names its project.
- **After the layers, three one-off fixes ran on production** (2026-12-21, console scripts, an
  event per changed row):
  - **A Dec 31 stand-in end gives way to portal evidence.** It becomes the day before the
    person's next affiliation of the same kind at that org starts, or their last workshop log or
    monthly report there, with a comment naming the new source.
  - **A stand-in FA and the same person's next FA at that org, starting within 90 days, fold as
    one stretch** through the deduper (layer 5's window). The survivor takes the first row's
    start, the second row's end and both codes.
  - **An FA FileMaker opened at registration and closed within a month is deleted when its notes
    say the person never attended or completed the training.** It records no facilitation, so
    ADR-0012 D7 doesn't keep it. Its comments move to the person, with a note naming its `PS…` code.
  - **A rerun of layer 1 would bring the deleted FAs back:** their codes are on no affiliation.
    The folded rows' codes are on the survivor, so it skips those.
- **Audit:** each layer logs one summary event and saves its report, not an event per row
  ([bulk data fixes](0012-importing-event-attendance.md) — kinds of change only).
- **Undo:** layers 1 and 3 and layer 4's titles tag their runs, the way `fm:import_people`
  does. `fm:undo_import_personnel`, `fm:undo_import_people_to_orgs` and
  `fm:undo_title_jobs_from_rolodex` (`RUN=…`) each take one run's new rows back before the next
  step touches them. The other steps have no undo; their report and summary event record what
  changed.
- **Dry runs see only real runs.** A dry run rolls back, so a layer's dry run reads what earlier
  layers' real runs left. Each step runs for real before the next one's dry run.
- **Review before running:** two Blazer queries preview layers 1–2 row by row (outcome, start and
  end dates and where each came from) and in counts, for admins to check first. They're on the
  tracking issue (#3134).

## Context

Organizations came in through `fm:import_orgs` (`OrganizationServices::ImportOrgs`, #2957),
not through ADR-0008's `fm:import_organizations`. Here is what that run left behind:

- **Every FileMaker organization's `ORG…` code is on a portal org.** It's either an org the
  run created, or an existing org that already carried one of the organization's project
  codes (`P…`).
- **One `ORG…` code can be on several portal orgs.** This happens when the organization's
  projects were already separate portal orgs (the run's "lands on more than one
  organization" list).
- **Projects weren't imported.** That's the orgs import's round two. A `P…` code is only on
  an org that already carried it before #2957.

ADR-0008's affiliations pass (`AffiliationServices::ImportFromFilemaker`, about 450 lines) does
a lot in one run:

- three source tables
- work addresses
- an AWBW Placeholder person for rows that name no one
- date-agreement rules for separate stretches
- primary-contact overrides
- reading "no longer with" notes

It also expects ADR-0008's org shape, where projects are nested orgs. That's too much to
review or undo as one run, and it doesn't fit what #2957 left. Run after `fm:import_personnel`,
it would also have placed, by guessing, exactly the rows round one sends to staff. So it's
deleted (with its specs) in the PR that adds round one, and what it did that nothing here
covers yet is listed under Later rounds.

FileMaker ties people to organizations in three places:

| Archive table | Rows | What a row is | Points at |
|---|---|---|---|
| `fm_personnels` | 8,907 | A person staffing a project: `Role`, `Status` | `PersonID` → Rolodex, `ProjectID` → `P…` |
| `fm_people_to_organizations` | 1,128 | A person's job at an organization: `Title`, `Notes` | `PersonID` → Rolodex, `OrgID` → `ORG…` |
| `fm_rolodexes` | 39,795 | A person's card, including `OrgID`/`Organization` + `Title` and work addresses | the card is the person |

Facilitator affiliations go first because they're what the portal's program status, reports
and reconciliation read (ADR-0001, ADR-0003 D1). Jobs feed none of that.

### Where FileMaker keeps facilitators

- **Personnel is FileMaker's facilitator record.** It's the child table of Projects
  (`prj_PRS__Personnel`): one row per person staffing one art program, with the `Role`
  FileMaker gave them (Leader, Liaison, Assistant; counts in ADR-0008). It hangs off a
  project, never an organization directly.
- **People-to-organizations was read as a job record** (reopened 2026-11-24, Open questions). It ties a person to an organization (`OrgID`),
  not a project, and its `Title` is free text staff typed. It has no role, status or program.
- **The two tables are separate, but name mostly the same people at the same organizations**
  (Research — 2026-11-24). Neither round's rules read the other's table to decide what
  kind of affiliation a row is.
- **So a title that mentions facilitating is a job.** A people-to-organizations title like
  "Group Facilitator" is a job staff typed, not a program assignment; if the person ran a
  program, their Personnel row says so.

## Decision — round one: Personnel → Facilitator affiliations

Personnel is FileMaker's record of who ran which art program, so **every row becomes a
Facilitator affiliation**: title exactly `Facilitator`, whatever role FileMaker gave.

**Built (2026-11-14):** `AffiliationServices::ImportPersonnel` + `fm:import_personnel`.

**Import only what has no open question; send the rest to staff** (decided 2026-11-14).
Every rule below is one we're sure of. A row that hits anything we aren't sure of is skipped,
counted under its reason, and left for staff to work from a saved Blazer query run after the
import. That query lists every Personnel row no affiliation carries the code of, with the
reason and links to the FileMaker Personnel, project and organization pages, the portal
person and org, and any Facilitator affiliations the portal already has for them. Why: a
skipped row costs a staff member a few minutes later; a wrong affiliation silently changes an
org's program status and is hard to find again.

### What production holds (profiled 2026-11-13)

- **9,037 rows.** Nearly every row has `PersonID`, `DateEntered`, `ProjectID`, `Status`,
  `Name` and `Role`; 27 have no `ProjectID`, so they're skipped. `DateTimeModified` is filled on only 3,805 rows (all 2021 or later),
  `ModifiedBy` on 793 and `EnteredBy` on 534, so most rows are credited to the import user.
- **Roles:** Leader 8,112, Liaison 611, Assistant 232, blank 80, plus `Leaders` and a
  surname typed into the field (1 each). So 8,724 rows (Leader, Leaders, Liaison) make a
  primary contact and 313 don't.
- **Statuses:** Inactive 7,220, Active 1,774, blank 33, Pending 3, Suspended 1, and 6 where
  Active and Inactive were typed over each other.
- **Dates are `YYYY-MM-DD HH:MM:SS`.** `DateEntered` runs 2001-05-10 to 2026-09-23; 17 are
  blank and one reads `10/23/0209`. The project's `CloseDate` is filled on only 353
  projects (2022 onward); `EndDate` is never filled.
- **End dates are mostly missing.** Of the 7,263 rows that don't stay open (any status but
  Active, blank included), only 832 sit on a project with a `CloseDate`; **6,431 have no end
  date anywhere** in Personnel or Projects. Three Active rows sit on a closed project.
- **Person matches:** across all 9,037 rows, 8,665 find exactly one person, 370 find nobody
  and 2 find several. Of the rows naming a person code nobody carries (2026-11-17): 194 name an
  agency card (193 of them a card that names a contact), 120 name a code with no Rolodex card in
  the archive at all (102 codes), and 8 name a card missing a first or last name. Each is
  skipped under its own reason. A name-and-email match of the remaining cards to portal people
  found nothing to link: every unlinked card the rows need is one of these. Of the 8,828 rows placed at an org, 8,483
  find exactly one person; 345 find nobody or several people and are skipped.
- **What's already in the portal** for those 8,483 rows: 6,648 have nothing there, 1,823
  have a Facilitator row there (1,371 of them undated, 2 made by a training), 155 have an
  old-app title there, and 1 row's code is already on an affiliation.
- **Where every row lands** (Blazer AR2, 2026-11-17, before the notes and same-stretch rules):
  2,251 import as-is (1,379 of them links to an FA the portal holds), 5,858 import with an
  inferred end date, and 927 need a person — the largest groups two current stretches (264,
  now mostly linked by the 90-day rule), an agency card as the person (239), no org with the
  project code (106) and person not in the portal (98).
- **Separate stretches are few.** Of the person-and-org pairs, 7,789 have one Personnel row
  (1,711 Active, 6,075 not, 3 with a blank status). 336 have two rows (30 with one Active,
  306 with none) and 7 have three or more (none Active). No pair has two Active rows.

- **Person:** the `Person` whose `filemaker_code` includes the row's `PersonID` (the Rolodex
  ID that `fm:import_people` recorded).
  - Nobody carries it, or the `PersonID` is blank: the row is **skipped and listed**.
    (ADR-0008's AWBW Placeholder for person-less rows waits.)
  - Several people carry it: the row is **skipped and listed**, since they're duplicates to
    merge first.
- **Organization — the project's org:** a Personnel row names a project (`ProjectID`), not an
  organization, and #2957 didn't import projects. So it lands at **the one org carrying the
  project's `P…` code**. Anything else is **skipped and listed**: no project, a project
  missing from `fm_projects`, a code on several orgs, or a code on no org.
  - **Never the umbrella** (decided 2026-11-13). A project no org carries isn't placed at
    its FileMaker organization's org. The portal has never relied on the umbrella: of 1,527
    affiliations carrying a project code, 1,515 sit at the org with that same code, and every
    such code is on some org. If projects later come in as their own orgs, these rows can be
    placed then.
  - No matching by name. Codes only.
  - **Where production's rows land** (2026-11-13, by project):

    | Placement | Projects | Personnel rows | Active |
    |---|---|---|---|
    | One org has the `P…` code (placed) | 1,903 | 8,828 | 1,755 |
    | Only the umbrella's code is on an org (skipped) | 12 | 97 | 0 |
    | `P…` code on several orgs (skipped) | 5 | 57 | 7 |
    | Project not in `fm_projects` (skipped) | 12 | 27 | 4 |
    | Umbrella on several orgs (skipped) | 1 | 1 | 0 |

    98% of rows that name a project are placed (8,828 of 9,010), including 1,755 of the
    1,774 Active rows. The other 27 rows name no project.
  - **A project code on several orgs is an org cleanup, not an import rule** (2026-11-14:
    7 codes, 14 orgs, 57 Personnel rows). Each pair is a duplicate or a mistake: one program
    under its old and new name (40 rows), an org named "DELETE", two test orgs carrying AWBW
    Staff codes, an audience split, and two codes on an unrelated org. Staff fix the orgs (merge,
    or remove the stray code) and rerun the import, which picks the rows up. Staff can work the
    skipped rows from a saved Blazer query listing each with links to its FileMaker
    Personnel, project and organization pages, the portal person, and the umbrella org.
- **What gets created:** an `Affiliation` with
  - `title`: `Facilitator`
  - `primary_contact`: true when the role is Leader or Liaison; false otherwise (Assistant,
    blank, anything else)
  - `filemaker_code`: `PrsnlRecID`
  - `event_registration_id`: NULL
  - a comment, topic "FileMaker import", naming the role and the row's notes
- **Idempotent:** if an affiliation already carries the row's `PrsnlRecID`, the row counts as
  `already_imported`.
- **Dates:**
  - **Start:** the row's `DateEntered`, when FileMaker put them on the program.
  - **Status:** `Active` stays open, with no end date; `Inactive` is saved `inactive`.
  - **Program status reads only affiliation dates** (decided 2026-11-14), and that stays.
    `FacilitatorProgramStatus` and `AffiliationPeriods` ignore `inactive`, so an Inactive row
    with no end date would count as running to today. So every Inactive row gets one.
  - **End date of an Inactive row, first that fits** (any candidate before its start or after
    yesterday is passed over):
    1. **their own notes** (decided 2026-11-17): the latest dated entry in the Personnel row's
       `Notes` saying they stopped ("no longer", "inactive", "deactivated", "removed", "not active"). Notes
       read as dated entries ("1/5/2012: No longer at agency.", "no longer at program
       01/2011"); each date owns the text after it, or the text before it when nothing follows.
       A full date is used as is; a month and year means the 1st of that month, the earliest
       day we know they were gone. Entries about starting ("Now children's leader. Activated")
       are ignored, and a year alone isn't read. A two-digit year is the latest one already
       reached ("6/24/19" is 2019). Losing a TalentLMS login or the liaison role isn't stopping
       (all three decided 2026-12-20). Notes saying the **program never started** end
       it on its start date, so the FA is zero-length and program status skips it (ADR-0001
       D8a): no program ran;
    2. the project's `CloseDate`, else its `EndDate`;
    3. their own last workshop log on that project (`fm_workshop_logs` `LeaderID` + `ProjectID`);
    4. the Personnel row's `DateTimeModified`, when staff last saved it — moved ahead of the
       workshop log when the row's own `Notes` say the person left, since that's when staff
       wrote it down (ADR-0008's pass read those notes too);
    5. the project's last workshop log, by anyone;
    6. December 31 of the year the row started, never later than yesterday (decided
       2026-11-17): a stand-in, since FileMaker says they stopped but not when, and a date is
       what keeps their history in program status. An ended program stays ended.
  - **The comment says where the end date came from,** and for the workshop logs, last-saved
    date and stand-in that FileMaker never recorded when they stopped. Notes that name other
    people stay in FileMaker; the comment quotes only the row's own notes, as before.
  - **Evidence in production** (2026-11-13, ended rows with no project `CloseDate`, each counted
    under its best source):

    | Best evidence | Rows | Range |
    |---|---|---|
    | Their own last workshop log on that project | 324 | 2019-11 to 2026-01 |
    | The project's last workshop log, by anyone | 2,094 | 2019-12 to 2026-02 |
    | Only the row's `DateTimeModified` | 570 | 2021-02 to 2026-09 |
    | Nothing (Dec 31 stand-in) | 3,443 | |

    Workshop logs only go back to late 2019 and `DateTimeModified` to early 2021, so neither
    reaches most of this history. The notes do (2026-11-17, rows that would otherwise get the
    stand-in): 1,360 have Personnel notes mentioning a year, mostly dated sign-offs like "no
    longer at program 01/2011"; 1,199 have notes with no year; 811 more have project comments
    mentioning a year; 9 have a note on the project; 38 have nothing.
  - **One task, not two** (decided 2026-11-17). The end dates were first a separate pass, to keep
    the inferred dates apart for review. Once the rule was settled, one task was simpler and
    leaves no gap where ended rows read as running; the report counts end dates by source.
- **Linking an existing affiliation:** a Facilitator affiliation (exact title) for the same
  person and org is linked when their dates agree (each the same or blank on one side, start
  still before end) and it doesn't already carry another Personnel code. It takes the code
  and fills its blank dates; a date the portal already holds stays. A Leader or Liaison turns
  its primary contact on (never off). Any other dates are a separate stretch, so the row comes
  in as a new affiliation. Rows titled with an old-app role (Leader, Liaison, …) aren't
  matched; Data health already lists them.
  - **The same stretch, dated by a training** (decided 2026-11-17): an Active row links to a
    current portal FA (no other Personnel code) starting within 90 days of FileMaker's date,
    which keeps its own dates — they come from the training — and takes the code; the comment
    notes FileMaker's date. In production 242 of the 264 rows the portal and FileMaker both
    showed as current were 2026 trainings, half within 12 days of each other and 80% within
    about 3½ weeks. Starts further apart still go to staff.
  - **Undated portal rows** (1,371 have no dates, so program status ignores them today): an
    Active Personnel row links and fills the start date — 1,302 person-and-org pairs in
    production — and from then on the org's program status counts it.
  - **When a pair has several Personnel rows** (343 pairs), they're read Active first, then
    newest `DateEntered` first, so an existing undated row takes the current stretch.
  - **Two rows that would make identical affiliations** (same dates and status, as when two
    of an org's projects were entered the same day) become one affiliation carrying both
    codes. `Affiliation#skip_if_duplicate` would otherwise refuse the second save. Layer 2
    does the same when the end date it gives a row makes it identical to another affiliation:
    the row folds into that one, which takes its code and comments.
- **Skipped for staff review** (each is a question this ADR doesn't answer):
  - a status other than Active or Inactive (blank 33, garbled 6, Pending 3, Suspended 1)
    that the row's own evidence doesn't settle. Read as Inactive instead, with the reason in
    its comment (decided 2026-12-15): Suspended; notes saying they stopped; a closed
    project. One status typed into the middle of the other (`acinactivetive`) reads as the
    whole word inside, the one typed last. 14 of the 43 were settled this way;
  - no readable start date, or one before 1990 (`10/23/0209`, likely 2009) or in the future;
  - a person code on no person or several, or a project code on no org or several;
  - an Active row on a project FileMaker closed (3), or a close date before the row was
    entered;
  - an Active row where the portal already has an open Facilitator affiliation for that
    person and org starting more than 90 days from FileMaker's date (two open stretches);
  - a row whose open/ended state disagrees with a Facilitator affiliation the portal holds
    for the same dates — including the 43 undated, open portal rows FileMaker calls
    Inactive. The portal row is left untouched; it doesn't even take the code.
- **Who and when** (the same as #2957):
  - `created_by` / `updated_by` come from `EnteredBy` / `ModifiedBy` through
    `StaffTranslation`. With no match, the import user from Settings is used.
  - `created_at` comes from `DateEntered`, and `updated_at` from `DateTimeModified`.
  - An existing row keeps its own stamps.
- **Running it** (the same as `fm:import_orgs`):
  - It writes. There's no dry run.
  - Batches of 500 rows each commit in their own transaction, so a stopped run keeps what
    it finished and a rerun picks up the rest.
  - **Activity** (decided 2026-11-17): the import runs with no `Current.source`, so its saves log
    no events of their own. It then writes one `create.affiliation` event per new affiliation,
    dated with FileMaker's `DateEntered` and credited to the staff FileMaker named (else the
    import user), so the history shows when FileMaker recorded it, not when the import ran.
    Comments, links to existing rows and org status updates log nothing, and the run logs one
    `import.affiliation` summary event with its counts and the saved report. Undo doesn't need
    events: every affiliation the import touches carries its `PS…` code and a "FileMaker
    import" comment.
  - It never runs reconciliation. That stays an admin's bulk action on an event, previewed
    row by row before anything changes.
  - The report is printed and saved as an ActiveStorage blob.
- **Report:**
  - a count for each outcome (`created`, `linked`, `merged`, `already_imported`, `skipped`,
    `failed`)
  - skipped rows counted by reason, then listed one by one with the reason
  - tallies of `Role` and `Status`
  - staff names no alias matches
- **Round one doesn't do:** the AWBW Placeholder, rows with no project (ADR-0008 used the
  person's Rolodex org), following merged projects (`MergerWithID`), addresses, or name
  matching.

## Research — 2026-11-24: Personnel and people-to-organizations

Run against production's FileMaker archive to find out what a people-to-organizations row
records. It covers all 1,128 rows (1,035 people) and changed no data.

### Who the rows are about

| What else FileMaker says about the person | Rows | % | Untitled | Title mentions facilitating | Other title |
|---|---|---|---|---|---|
| Personnel row on a project of this same organization | 1,038 | 92.0 | 752 | 7 | 279 |
| Personnel rows, but only at other organizations | 39 | 3.5 | 20 | 0 | 19 |
| No Personnel row, but led a workshop log or has a facilitator-since year | 2 | 0.2 | 2 | 0 | 0 |
| No sign of facilitating | 49 | 4.3 | 31 | 0 | 18 |

- **Nearly all are facilitators there,** but that's who the rows are about, not what each row
  records: someone who facilitates at an organization can also work there.
- **Of the 1,038,** 65 have several Personnel rows at the organization, 331 have led a workshop
  log anywhere, and 1,014 have a facilitator-since year on their Rolodex card.
- **No title is "Leader".** Leader is a Personnel role, and round one makes every Personnel row
  it imports a Facilitator affiliation. The one row titled `Liaison` has a Personnel row at the
  same organization.

### Whether the rows mirror Personnel

The 1,038 rows with a Personnel row at the same organization. Dates compare against the
Personnel row entered closest in time; "Active" is any Personnel row there.

| `DateEntered` apart | Rows | Untitled | Left, none Active | Left, one Active | Not left, one Active | Not left, none Active |
|---|---|---|---|---|---|---|
| Same day | 2 | 2 | 0 | 0 | 1 | 1 |
| Within 30 days | 21 | 14 | 3 | 0 | 0 | 18 |
| Within a year | 277 | 208 | 163 | 0 | 7 | 107 |
| Over a year | 738 | 528 | 525 | 11 | 5 | 197 |

- **They were entered separately:** 23 rows (2.2%) are within 30 days; 738 (71%) are over a year
  apart.
- **They're about facilitators who stopped:** 24 rows (2.3%) have an Active Personnel row there;
  about 21% of all Personnel person-and-org pairs do.
- **The notes don't track Personnel's status:** nothing there is Active for 98% of the rows that
  say the person left (691 of 702), and for 96% of those that don't (323 of 336).
- **Those 323 would come in open as Facilitator affiliations,** making ended facilitators count
  toward program status.
- **11 rows say the person left while Personnel there is Active.**

### Whether the rows match the Rolodex card

| The row's `OrgID` | Rows | Says they left | No left note | Untitled | Titled |
|---|---|---|---|---|---|
| Same as the card's | 47 | 14 | 33 | 32 | 15 |
| Different from the card's | 239 | 148 | 91 | 145 | 94 |
| The card has none | 842 | 596 | 246 | 628 | 214 |

- **Where a card names an organization, 84% of rows (239 of 286) name a different one,** so the
  table reads mostly as other or earlier organizations.
- **The 842 show less.** How many cards lack an `OrgID` in general isn't profiled.

### Titles, notes, and who saved the rows

- **Titled (323):** almost all real job titles; 304 (94%) say the person left.
- **Untitled (805):** 454 (56%) say the person left. The row shows a link to an organization;
  nothing shows it's a job.
- **When:** 1,108 rows were entered in 2022 or later.
- **Who:** 12 names appear in `ModifiedBy`, some of them the same person twice. One last saved
  764 rows (68%) and 615 of the untitled ones (76%); another's 21 rows are all untitled and
  dated the same day. Asking those staff what an untitled row meant is the next step.

### Where else affiliation dates can be found

| Source | Start | End |
|---|---|---|
| Personnel | `DateEntered` (round one's start) | None of its own; dated `Notes` and `DateTimeModified` stand in |
| People-to-organizations | `DateEntered` | `ModificationTimeStamp`, when `Notes` say they left |
| Rolodex | `FacilitatorSinceYear` and `FacilitatorSinceMonth`: when the person became a facilitator | Facilitator end dates can be found here too; the field isn't confirmed. `DropDate` is the candidate, though it sits beside the volunteer fields |
| Project | `StartDate`: when the program began | `CloseDate`, else `EndDate`: when the program ended |

- **A Rolodex date is the person's, not one organization's.** With Personnel rows at several
  organizations, it can't say which one it dates.
- **A project date is the program's.** It could bound a Facilitator affiliation's start and end,
  or potentially supply them.
- **Already used:** round one ends Inactive rows on `CloseDate`, else `EndDate`. The people
  import reads the facilitator-since fields into `people.member_since`.
- **Not used for affiliations:** the Rolodex dates, and a project's `StartDate`.
- **Coverage known:** `CloseDate` is on 353 projects and `EndDate` on none (2026-11-13); a
  facilitator-since year is on the cards of 1,051 of these 1,128 rows.
- **Not profiled:** `DropDate` and `StartDate` coverage, and how either agrees with Personnel.

## Decision — round two: people-to-organizations → job affiliations

### What production holds (profiled 2026-11-13 and 2026-11-14)

- **Every row has** `PersonID`, `OrgID`, `ModifiedBy`, `DateEntered` and
  `ModificationTimeStamp`. `Notes` is filled on 758 rows; `Title` on only 323.
- **805 rows (71%) have no title.** The table mostly records *that* someone is at an
  organization, not their job there.
- **Dates are all written `YYYY-MM-DD HH:MM:SS`.** They run from 2020-10-28 to 2026-09-25, so
  this table only covers the last six years. `DateEntered` never has a time of day.
- **Titles are almost all real job titles** (Therapist 14, Program Manager 7, Case Manager 6,
  Advocate 5, …). One row is titled `facilitator`, lowercase, and a few name facilitating
  inside a longer title ("Group Facilitator" 2, "Youth Empowerment Facilitator"). None is
  titled exactly `Facilitator`.
- **One row is titled `Liaison`,** an old-app role. It comes in as written, and the Data
  health check "Affiliations still titled with an old-app role" lists it for staff.
- **Most rows say the person left.** 757 of the 758 notes read exactly "No longer with
  organization", which the `LEFT_NOTE` wording ends; the other reads "Left in 2016", which it
  doesn't. So about two in three job affiliations from this table come in ended.
- **Matching** (profiled 2026-11-14): 845 rows find exactly one person and one org. 254 find
  one person but an `OrgID` on several orgs, 25 find no person, 3 find no org, 1 finds several
  people.
- **ORG codes on several orgs** (2026-11-14): 249 `ORG…` codes sit on 537 portal orgs; 69 of
  those codes carry 260 people-to-organizations rows. Each org holding a repeated code also
  holds its own project code, so these are a FileMaker organization's programs: #2957 put the
  organization's code on every program org it found. Only 22 of the 69 codes (67 rows) are
  audience copies of one name ("… Women's" / "… Combined"); 47 (193 rows) are differently
  named programs or sites.
- **Little is already in the portal** (2026-11-14, before the Personnel import): of the 845
  matched rows, 103 have some affiliation at that org, none with the same title, and none
  already carries the row's code.
- **How it compares to Personnel and the Rolodex** is in Research — 2026-11-24.
- **Staff stamps all resolve.** Every name in `ModifiedBy` answers to a recorded staff alias,
  so no row falls back to the import user for want of one.
- **Repeats:** 16 person-and-org pairs appear more than once (33 rows); 10 of them with the
  same title (21 rows), which become one affiliation carrying every code.

### Rules

- **Person:** as in round one.
- **Organization:** the `Organization` whose `filemaker_code` includes the row's `OrgID`.
  - No org carries it: the row is **skipped** ("organization not imported").
  - Several orgs carry it (the code was spread across programs): placed by the 2026-11-14
    clues (Open questions); a row they don't settle is **skipped and listed** for staff.
  - No matching by name. Codes only.
- **Settled 2026-12-02** (Open questions): every row is a job affiliation, titled or not.
- **A row with no title is an untitled job affiliation** (decided 2026-11-17; 805 rows, 71% of
  the table). It still records that the person was at the organization, with the same dates
  as any row here.
- **Every row is a job affiliation** (decided 2026-11-13). Titles come in as written, so
  nothing this round makes counts toward program status or is touched by reconciliation
  (ADR-0003 D1).
  - The one `facilitator` row keeps its lowercase title. The portal's Facilitator test is an
    exact, case-sensitive match on `Facilitator`, so it stays a job affiliation.
  - A row titled exactly `Facilitator` would become a Facilitator affiliation, so it's
    skipped and listed instead. Production has none.
- **What gets created:** an `Affiliation` with
  - `title`: `Title`, squished and clipped
  - the dates FileMaker knows (below)
  - `filemaker_code`: `RecordID`
  - `event_registration_id`: NULL
- **An existing affiliation is linked, not duplicated.** If the person already has a job
  affiliation at that org with the same title (ignoring case), it gets the `RecordID` added
  to its codes, and FileMaker's dates fill any of its dates that are blank (below). A
  Facilitator affiliation is never linked, so this round never changes one.
- **Idempotent:** if an affiliation already carries the row's `RecordID`, the row counts as
  `already_imported`.
- **Dates: replaced 2026-12-02** (Open questions): no start date, `DateEntered` becomes
  `created_at`, and a left note ends on the last save. The 2026-11-13 rule, for the record:
- **Dates: whatever FileMaker knows goes on the affiliation** (decided 2026-11-13). This
  table has no start or end date of its own, so the import reads its two record dates:
  - **Start:** `DateEntered`, the first day FileMaker records the person at the org. A job
    affiliation is normally undated (ADR-0003 D1) because we rarely know when it began; here
    we know at least this much.
  - **No start when the notes say they left** (decided 2026-11-17). Staff often entered the row
    and marked the person gone in one sitting, so `DateEntered` would read as a one-day job, and
    "Left in 2016" was entered in 2020 or later, after its own end. The row reads "was there,
    had left by this date".
  - **End:** only when `Notes` say the person left: "no longer with/at/works/employed" (the
    `LEFT_NOTE` wording ADR-0008 used) or "left" (decided 2026-11-14, for the one note reading
    "Left in 2016"). A note naming the year they left ends on December 31 of that year, the
    latest day it allows; otherwise the end date is the date of `ModificationTimeStamp`, the
    last time staff saved the row, when they already knew. An end date in the past makes the row
    inactive on save. With no `ModificationTimeStamp`, the row is saved `inactive` with no
    end date.
  - **The comment says when an end date is a stand-in:** FileMaker never recorded the real
    day they left, only that they had left by then.
  - **A linked existing row takes only the dates it's missing.** A date the portal already
    holds stays, since staff may have corrected it. A fill that would put the end before the
    start is skipped, and the row is listed in the report.
  - **No `LEFT_NOTE`, no end date.** The row reads as active from `DateEntered` on, because
    FileMaker says nothing more.
- **Notes:** any non-blank `Notes` become a comment on the affiliation, topic
  "FileMaker import".
- **Who and when:** as in round one, except this table has no `EnteredBy`, so both stamps
  come from `ModifiedBy`; `updated_at` comes from `ModificationTimeStamp`.
- **Running it:** as in round one, with `Current.source = "fm_import_people_to_orgs"`.
- **Report:**
  - a count for each outcome
  - the skipped and failed rows
  - the rows whose org or person code is on several records
  - linked rows whose FileMaker dates couldn't be filled (end before start)
  - a tally of titles
  - staff names no alias matches
- **Round two doesn't do:** primary contact, addresses, a placeholder person, or name
  matching.

## Layer 4 — Rolodex titles, agency contacts and work addresses (decided 2026-12-02)

Each person's Rolodex card names the organization they work at (`OrgID`), their `Title` there
and the addresses they work at; an agency's own card names its contact. Layer 4 skips cards
marked for deletion, and touches only people the portal already holds. Both steps run dry
first and rerun as a no-op.

- **Titles first (`fm:title_jobs_from_rolodex`,
  `AffiliationServices::TitleJobsFromRolodex`).**
  - **The org:** the one the card's `OrgID` names. A code on several orgs goes to the one the
    person holds an affiliation at; none or several, and the card is skipped. A card with no
    `OrgID` isn't read (no name matching).
  - **An untitled job there takes the title** — the open one first, then the one FileMaker
    saved last. A comment names the card. This is what lets layer 5 fold untitled imports by
    title.
  - **No untitled job there: a titled job is made** — open, no start date (ADR-0003 D1), added
    the day FileMaker last saved the card, credited to who saved it. Listed for staff when
    they hold a job there with another title, or when everything else they hold there has
    ended (the card may be stale: 84% of people-to-organizations rows name a different
    organization from the card, Research above).
  - **A card with no title still places them: an untitled job** (decided 2026-12-16) — when
    they hold no affiliation at the card's org, open with no start date, added the day
    FileMaker last saved the card; ended that day, inactive, when the card's `Status` is
    Inactive or Deceased. A job, not an FA: none of these cards' `Classification` values marks
    a facilitator — they're mostly blank, donors, vendors, mailing lists and agency staff — so
    the card only says where they work. Before this, 5,304 imported people held no affiliation
    at all because their card had no title.
  - **A job already holding the title** (ignoring case) is left alone; a card titled exactly
    `Facilitator` is skipped, since only Personnel makes FAs.
  - **Undo:** `fm:undo_title_jobs_from_rolodex RUN=…` deletes the jobs one run made; titles it
    gave stay, with their comments.
- **Then work addresses (`fm:link_work_addresses`,
  `AffiliationServices::LinkWorkAddresses`), per ADR-0010.**
  - **Which addresses:** the card's worksite (`WorksiteAddrsID`) and any of its addresses typed
    Work. The people import leaves these off the person.
  - **The org:** one the person is affiliated with — the one the address row's `OrgID` names,
    else the one the card's names, else the only org they hold affiliations at. Anything else
    is skipped and listed.
  - **The address:** joins the org's address carrying its code, or one on the same street in
    the same city (`FmAddressAttributes.held`), taking the code; otherwise it's added, typed
    work, primary only when the org has none.
  - **The affiliations:** every one the person holds there, open or ended. One the import
    layers made (a create event from layers 1, 3 or 4) trades the sole address it defaulted to
    for this one; one staff or a training made takes it only when it names none. The worksite
    goes first, so it's the one they point at; further work addresses only land on the org.
    Each affiliation it points gets a comment naming the card, the address, and the one it had
    (or blank), so a repoint can be traced and put back.
- **Then agency contacts (`fm:primary_contacts_from_agency_cards`,
  `AffiliationServices::PrimaryContactsFromAgencyCards`).** An agency card's `PrimaryContactID`
  names a person card. Their open affiliations at the agency's org (the org carrying the card's
  code, else its `OrgID`'s) turn primary contact on, with a comment. Only on, never off. A
  contact with nothing open there is listed, never given an affiliation. Layer 1 already sets
  primary contact from the Personnel role (Leader, Liaison), and layer 5 carries it.

## Later rounds (sketch; each one gets decided here before it's built)

3. **Rolodex card `OrgID` + `Title` → job affiliation.** Now layer 4 (above).
4. **Work addresses → the organization** (ADR-0008, ADR-0010). Now layer 4 (above).
5. **More end dates from FileMaker's other notes.** The import reads each Personnel row's own
   notes. The project's `Comments` and `MessageText` (811 stand-in rows mention a year there)
   and `fm_notes` (616 dated notes on a project, org or Rolodex card) aren't read yet; a later
   pass could move a stand-in end date to what they say, touching only affiliations whose
   comment names the stand-in.

Also in ADR-0008's pass, left out on purpose until a round decides them:

- **Agency cards are organizations, not people** (decided 2026-11-17). The organizations import
  already read them. A Personnel or job row naming an agency card as its person is skipped
  ("names an agency card, not a person") for staff; production has 158 such cards on those
  rows. No round turns an agency card's contact into a person.
- **AWBW Placeholder** — a Personnel row naming no person gave an otherwise empty org one
  Facilitator affiliation for a placeholder person, to keep the program's history.
- **Personnel rows with no project** (27) — placed at the org on the person's Rolodex card.
- **Old-app titles** — an existing Leader/Liaison/Assistant/"default" row at the org matched
  as a Facilitator. Round one matches only exact `Facilitator`; Data health lists the rest.

## Open questions

- **Layer 4 (decided 2026-12-02):**
  - A card title fills an untitled job there, else makes a titled one; stale-looking ones are
    listed.
  - A work address points ended affiliations too: it's the best record of where they worked.
  - An agency card's contact gets primary contact on their open affiliations there.
- **Round two: is a people-to-organizations row a job affiliation, a Facilitator affiliation,
  or both?** (reopened 2026-11-24; decided below). 1,038 of
  1,128 rows name someone with a Personnel row at the same organization; 752 of those have no
  title.
  - **Ways a row could come in:**
    - A job affiliation, titled or not (the rules as written).
    - Titled rows as job affiliations; untitled rows on hold until staff say what they meant.
    - Both: the Facilitator affiliation and the job affiliation share the row's dates.
  - **What to weigh:** the research argues against a mirror of Personnel, and against Facilitator
    affiliations sharing these rows' dates. A titled row is well supported as a job; an untitled
    one isn't.
  - **Also to settle:**
    - The 90 rows with no Personnel row at that organization: whether to infer a Facilitator
      affiliation for any, or list them for staff.
    - The 91 rows with no left note whose card names a different organization: open jobs as
      written, open and listed for staff, or skipped for staff.
    - Whether Rolodex and project dates should fill or check affiliation dates.
  - **Decided 2026-12-02 (#3131): every row a job affiliation, never a Facilitator one.**
    - Personnel is the facilitator record, and layer 1 already makes those FAs. An FA from
      these rows would double-count, and most of them only say the person left.
    - Untitled rows come in as untitled JAs: a link to the organization, which ADR-0003 D1
      allows (the kind decides, not the title).
    - The 90 rows with no Personnel row there: JAs only, listed for staff. No inferred FA; FAs
      come from Personnel or a training.
    - The 91 open rows whose card names another organization: imported open, as written, and
      listed for staff.
    - No start date, per ADR-0003 D1 (2026-11-30): nothing stamps a JA's start. The row's
      `DateEntered` becomes its `created_at`, so it shows as "Added …". This replaces the
      2026-11-13 "Dates" rule below. A "No longer with" note ends it on the day the row was
      last saved, as layer 2 does for Personnel. "Left in 2016" does too, not December 31,
      2016.
    - Rolodex and project dates neither fill nor check JA dates.
- **Meanwhile** the FileMaker archive shows a person's facilitator and job affiliations side
    by side, with each row's dates (#3048). That's display only: people-to-organizations rows
    sit under "Job affiliation" there, and nothing is imported by it.
- **Round two: the 260 rows whose `OrgID` is on several orgs** (decided below). A same-name merge (`fm:merge_same_named_organizations`) would settle only the
  22 audience-copy codes (67 rows). Candidate rules, strongest first: the one org carrying a
  project the person staffed (their own Personnel row); the one org where they already have an
  affiliation; the one org named "… Combined" (43 codes, 198 rows — usually the org already
  holding the affiliations). Blazer E1 counts how many rows each clue settles.
  - **What the clues settle** (production, 2026-11-14, strongest clue first):

    | Clue | Rows |
    |---|---|
    | A project the person staffed is on exactly one of the orgs | 201 |
    | They already have an affiliation at exactly one of the orgs | 1 |
    | Exactly one of the orgs is named "… Combined" | 31 |
    | Their own clues point at several of the orgs | 20 |
    | No clue | 7 |

  - **Decided 2026-11-14: place by the first clue that settles it (233 rows); send the other
    27 to staff.** The person's own clues come first. Where they say nothing, the "… Combined"
    org is close enough: for a job affiliation the exact program matters little, and it's
    usually the org already holding the affiliations. Rows whose own clues point at several
    orgs, or with no clue, go to staff.
- **Round one: reconcile vs history** (open since ADR-0008). **Moot since #3099**, which removed
  the Reconcile affiliations page. Attendance now changes only the FA a registration holds
  (#3074), and imported FAs hold none, so nothing ends them automatically.
