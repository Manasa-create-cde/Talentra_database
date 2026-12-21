# Member 3 — Jobs, Applications & Sourcing

PostgreSQL schema from the reviewed Talentra data dictionary, aligned with the hackathon docket.

## Deliverables

| File | Schema | Tables |
|------|--------|--------|
| `01_jobs_schema.sql` | `jobs` | 15 |
| `02_sourcing_schema.sql` | `sourcing` | 4 |
| `member3_all_schemas.sql` | both | 19 |

## Tables

### jobs
- `job_requirement` — posting lifecycle, publish state, consultant openness
- `job_position` — headcount / filled_count
- `job_requirement_skill`, `job_requirement_assignment`
- `questionnaire`, `questionnaire_question`, `questionnaire_option`
- `application`, `application_answer`
- `application_status_history` (**append-only**)
- `interview`, `job_offer`, `placement`
- `job_shortlist`, `job_shortlist_entry`

### sourcing
- `sourcing_request`, `sourcing_request_candidate`
- `outreach_batch`, `outreach_recipient`

## Docket hardening applied

1. **Date / range CHECKs** (Rule group 3):
   - experience max >= min; salary max >= min; currency required when salary present
   - interview end >= start
   - offer valid_until >= offer_date
   - assignment assigned_to >= assigned_from
   - placement left_on >= joined_on
   - position filled_count <= headcount

2. **Append-only**: `application_status_history` has no `updated_at` / `updated_by`.

3. **Soft delete**: `deleted_at` on business entities.

4. **Consultant rule**: `job_requirement.is_open_to_consultants` + `sourcing_request`.

5. Identity PKs, FK RESTRICT, length/money CHECKs, FK indexes.

## Dependencies (create first)

- `administration.user_account`
- `master.*` (lookup_value, currency, city, country, skill, job_role, industry, app_language)
- `organisation.organisation`
- `profile.candidate_profile`, `profile.resume_version`
- `notification.notification_delivery` (for outreach_recipient)

## Apply

```bash
psql -v ON_ERROR_STOP=1 -f 01_jobs_schema.sql
psql -v ON_ERROR_STOP=1 -f 02_sourcing_schema.sql
# or
psql -v ON_ERROR_STOP=1 -f member3_all_schemas.sql
```
