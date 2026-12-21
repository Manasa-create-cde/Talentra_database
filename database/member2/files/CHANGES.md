# Member 2 – Profile, Organisation and Account: what changed vs the data dictionary

Engine: PostgreSQL 14+ (tested on 16). 30 tables: 21 in `profile`, 9 in `organisation`.

## Load order
`00_common_support` → `01_organisation_schema` → `02_profile_schema` → `03_integration_fks` (after Jobs exists) →
`04_lookup_type_guards` (after master lookups are seeded) → `05_security_rls` (after `administration.block_entry` exists) →
`06_audit_triggers` (after `administration.audit_event` + AUDIT lookups exist).
`test/00_stub_dependencies.sql` + `test/smoke_tests.sql` let you test your part alone (52 checks, all pass).

## Corrections made to the dictionary (because the docket says so)
| # | Table.column | Change | Docket reason |
|---|---|---|---|
| 1 | referral.referred_user_id | NOT NULL → nullable (+ CHECK converted_at needs a user) | A person is referred before they register; NOT NULL made that impossible |
| 2 | account_status_history.from_status_id | NOT NULL → nullable | First status has no previous status |
| 3 | organisation_verification.idempotency_key | rule said "NULLs allowed" but column was NOT NULL → kept NOT NULL + UNIQUE | Section 6 idempotency |
| 4 | candidate_profile.text_language_id, organisation.description_language_id | **new columns** | Rule group 7: record language of user-entered text (Docket Gaps item) |
| 5 | candidate_profile.completion_pct | default 0 added | Rule group 3: boolean/numeric flags need a stated default |
| 6 | all TEXT columns without a limit | `char_length <= 500` (codes 100, hashes 128, URLs 2000, ciphertext 2000); `resume_text` stays unbounded | Rule group 3 free text; unbounded only for resume body |
| 7 | salary columns | amount present ⇒ currency present; unknown stays NULL | Rule groups 3 and 5 |

## Rules added that the dictionary did not enforce
- **Dates**: education/work/project end ≥ start; recruiter map and account-admin periods end ≥ start; verification completed ≥ requested; DOB not in future.
- **No overlap (EXCLUDE gist)**: recruiter↔organisation mapping (B34) and account-administrator periods.
- **Uniqueness (all partial `WHERE deleted_at IS NULL`)**: one profile per user, one skill/language/enrolment/saved job per candidate, one primary contact/address per kind, one default resume, one headquarters per organisation, one tax identifier per country+type (lookup hash), legacy-sync key, idempotency key.
- **Contact**: email or phone required, email lowercase, phone E.164 + country.
- **Closure table** `organisation_hierarchy_path` maintained by trigger; parent must be in the same account; cycles rejected.
- **Account status history** written by a trigger, so it cannot be skipped. 
- **Append-only** (trigger; only role `talentra_retention` may DELETE): completion score, view history, activity log, search history, account status history.
- **Assessment score ≤ assessment maximum** (trigger, cross-table).
- **Lookup type guard** (04): a status value cannot be stored in a gender column. Codes proposed in that file must exist in `master.lookup_type`.
- **Partitioning** (B73): `profile_view_history` and `candidate_activity_log` by month, `part_<table>_<yyyymm>`, plus default partition.

## Security (Section 3) – enforced in the database
Roles `talentra_candidate / employer / recruiter / consultant / admin / retention`; row-level security on candidate and organisation tables:
recruiters only see mapped organisations (R1), blocked parties see no candidate rows at all (R2), no INSERT/UPDATE for recruiters (R3),
contact details and resumes are not readable by external roles (R4), encrypted tax value hidden by column-level GRANT (R5). Sensitive actions are audited by `06`.

## Deviations to record in the schema justification document
1. Composite PK `(id, viewed_at)` / `(id, occurred_at)` on the two partitioned tables (PostgreSQL requires the partition key in the PK); `id` still comes from a sequence and is the logical key.
2. Currency FK is `CHAR(3)` to `master.currency.code` (natural key) – already in the Deviation Register.
3. Append-only tables carry no `updated_*`; closure table carries no `created_by`/`updated_*` – already in the register.
4. FK columns named by role (`created_by`, `status_id`, `ancestor_org_id`) – already in the register. Abbreviations used by my tables: `pct`, `org` (add to Abbreviation Register).
5. FKs to `master.lookup_value` and `created_by/updated_by` have no index (low cardinality / write cost).

## Things other members must provide
- Master: `lookup_type` codes listed at the bottom of `04_lookup_type_guards.sql`; `currency.code CHAR(3)`; `lookup_value.lookup_type_id`.
- Administration: `block_entry.blocked_org_id` FK → `organisation.organisation(id)` (commented line in `03`); AUDIT_ACTION codes used by `06`.
- Jobs / Billing / Sourcing / Licensing: their `organisation_id` FKs point at `organisation.organisation`.

## Not done (needs your call or your team's)
- Recruiter mapping does not check that the user actually holds the RECRUITER role (lives in Administration).
- Profile visibility setting (public / private) is not used in RLS yet; only blocking is.
- Retention values are in the workbook's Retention Policy sheet; the purge job itself is not written.
- Sections 8, 10-12 of the docket were not in the PDF, so KPI/performance/RTO items are not covered here.
