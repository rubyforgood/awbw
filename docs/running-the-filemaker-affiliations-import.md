# Running the FileMaker affiliations import

## TL;DR

For each step: dry run, read the report, then rerun with `DRY_RUN=false`. Finish a step for
real before dry-running the next.

0. Org addresses: `bin/rails fm:import_fm_org_data`
1. Facilitators: `bin/rails fm:import_personnel`
2. Their end dates, right after 1: `bin/rails fm:end_imported_personnel`
3. Jobs: `bin/rails fm:import_people_to_orgs`
4. Job end dates: `bin/rails fm:end_imported_people_to_orgs`
5. Job titles: `bin/rails fm:title_jobs_from_rolodex`
6. Work addresses: `bin/rails fm:link_work_addresses`
7. Primary contacts: `bin/rails fm:primary_contacts_from_agency_cards`
8. Fold duplicate facilitators: `bin/rails fm:dedupe_imported_personnel`
9. Fold duplicate jobs: `bin/rails fm:dedupe_imported_people_to_orgs`

## Before step 0

- [ ] An import user is chosen on the app settings page. Every step stops without one, and new
      rows are credited to it.
- [ ] Staff aliases are loaded (`data:load_staff_aliases`). Step 0 stops without them.
- [ ] Admins have checked the Personnel preview in Blazer (the query is on the tracking issue).
- [ ] The database has a recent backup.

## Why this order

- **0 first.** Affiliations point at an org address, and step 6 matches work addresses to the
  ones step 0 brings in.
- **2 right after 1.** Program status reads only dates. Until step 2 runs, imported Inactive
  facilitators count as running.
- **Real runs before the next dry run.** A dry run rolls back, so the next step's dry run sees
  only what earlier real runs wrote.
- **A dry run's counts can differ a little from the real run's.** Dry runs roll back batch by
  batch, so two identical rows in different batches show as "created" in the dry run and
  "merged" in the real one.
- **5 before 6.** A job that step 5 creates gets its work address in step 6.
- **Dedupe last.** Steps 8–9 compare rows that already carry everything FileMaker holds. Step 9
  matches jobs on title, so it waits for step 5.

## Each step

Step 0 is in `lib/tasks/fm_import_organizations.rake`; the rest are in
`lib/tasks/fm_import_personnel.rake`. The plan and its rules are in ADR-0011
("Revised plan" and "Layer 4").

| Step | Layer | Task | What it does | Code |
|---|---|---|---|---|
| 0 | 0 | `fm:import_fm_org_data` | Fills FileMaker addresses, phones and email onto orgs that already carry a code. Creates no orgs. | `OrganizationServices::ImportFmOrgData` |
| 1 | 1 | `fm:import_personnel` | Turns Personnel rows into facilitator affiliations. Skips any row it can't place, with the reason. | `AffiliationServices::ImportPersonnel` |
| 2 | 2 | `fm:end_imported_personnel` | Gives imported Inactive rows an end date. A comment names where the date came from. | `EndImportedPersonnel`, `PersonnelEnd` |
| 3 | 3 | `fm:import_people_to_orgs` | Turns people-to-organizations rows into job affiliations. No start date. Lists rows for staff to check. | `ImportPeopleToOrgs` |
| 4 | 3 | `fm:end_imported_people_to_orgs` | Ends "No longer with" jobs on the day FileMaker last saved the row. | `EndImportedPeopleToOrgs` |
| 5 | 4 | `fm:title_jobs_from_rolodex` | Copies each Rolodex card's title onto the person's job at that org. Creates the job if there is none. A card with no title makes an untitled job where they hold nothing at that org. | `TitleJobsFromRolodex` |
| 6 | 4 | `fm:link_work_addresses` | Adds each card's work address to the org and points the person's affiliations there at it. A comment names the address each one had. | `LinkWorkAddresses` |
| 7 | 4 | `fm:primary_contacts_from_agency_cards` | Marks each agency card's contact as primary contact on their open affiliations at that org. | `PrimaryContactsFromAgencyCards` |
| 8 | 5 | `fm:dedupe_imported_personnel` | Folds each imported facilitator into the portal one for the same stretch. Lists pairs it can't decide. | `DedupeImportedPersonnel` |
| 9 | 5 | `fm:dedupe_imported_people_to_orgs` | Same for jobs: same title, or an untitled job into a titled one. | `DedupeImportedPeopleToOrgs` |

## Reports and activity

- Every run prints its report and saves a copy. It prints how to read the copy back:
  `bin/rails runner 'puts ActiveStorage::Blob.find(<id>).download'`.
- A real run logs one summary event that points at its report. It doesn't log one per row.
- A real run commits in batches. If it stops partway, rerun it; it skips the rows it already
  finished.

## Taking a run back

Every run prints its run name. To take a run back, pass that name as `RUN=`:

| Takes back | Command | Use it before |
|---|---|---|
| Step 1 | `DRY_RUN=false bin/rails fm:undo_import_personnel RUN=…` | step 2 |
| Step 3 | `DRY_RUN=false bin/rails fm:undo_import_people_to_orgs RUN=…` | step 4 |
| Step 5's new jobs (titles it gave stay) | `DRY_RUN=false bin/rails fm:undo_title_jobs_from_rolodex RUN=…` | step 6 |

- Rows that changed since the run, such as ones tied to a registration, are kept and listed.
- Steps 2, 4, 6, 7, 8 and 9 have no undo task. Their report and summary event record what
  changed.
- Steps 8 and 9 delete the row they fold. Its merge comment on the row kept names the deleted
  row's id, dates, title, address, primary contact and inactive flag.
