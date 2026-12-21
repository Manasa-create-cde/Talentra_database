-- Smoke tests for Member 2 modules (Profile, Organisation and Account).
-- Run after: test/00_stub_dependencies.sql, 00..06. Prints PASS/FAIL per rule; rolls back at the end.
BEGIN;
CREATE TEMP TABLE t_result (label text, ok boolean);
GRANT ALL ON t_result TO PUBLIC;
CREATE FUNCTION pg_temp.expect_error(p_label text, p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  BEGIN EXECUTE p_sql; INSERT INTO t_result VALUES (p_label, false);
  EXCEPTION WHEN OTHERS THEN INSERT INTO t_result VALUES (p_label, true); END;
END $$;
CREATE FUNCTION pg_temp.expect_true(p_label text, p_sql text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v boolean;
BEGIN EXECUTE p_sql INTO v; INSERT INTO t_result VALUES (p_label, coalesce(v,false)); END $$;
CREATE FUNCTION pg_temp.lv(p_type text, p_code text DEFAULT 'v1') RETURNS bigint LANGUAGE sql AS
$$ SELECT lv.id FROM master.lookup_value lv JOIN master.lookup_type lt ON lt.id = lv.lookup_type_id WHERE lt.code = p_type AND lv.code = p_code $$;

-- fixtures (ids are asserted below, so make the test repeatable: restart the sequences of the tables it fills)
DO $$ DECLARE q text; BEGIN
  FOR q IN SELECT format('%I.%I', schemaname, sequencename) FROM pg_sequences
            WHERE schemaname IN ('profile','organisation','administration','jobs') OR sequencename IN ('currency_id_seq','country_id_seq','city_id_seq','skill_id_seq','qualification_id_seq','app_language_id_seq')
  LOOP EXECUTE format('SELECT setval(%L, 1, false)', q); END LOOP;
END $$;
INSERT INTO administration.user_account (email) SELECT 'u' || g FROM generate_series(1,8) g;   -- ids 1..8 (1 = system)
INSERT INTO master.currency (code) VALUES ('INR'); INSERT INTO master.country (iso2) VALUES ('IN');
INSERT INTO master.city (name) VALUES ('Kurnool'); INSERT INTO master.skill (name) VALUES ('Python'); INSERT INTO master.qualification (name) VALUES ('B.Tech');
INSERT INTO master.app_language (code) VALUES ('en');

-- ---------- Profile ----------
INSERT INTO profile.candidate_profile (user_id, full_name, profile_visibility_id, verification_status_id, source_system_id, created_by)
VALUES (2, 'Asha Rao', pg_temp.lv('PROFILE_VISIBILITY'), pg_temp.lv('VERIFICATION_STATUS'), pg_temp.lv('SOURCE_SYSTEM'), 1);
INSERT INTO profile.candidate_profile (user_id, full_name, profile_visibility_id, verification_status_id, source_system_id, created_by)
VALUES (3, 'బి. కుమార్', pg_temp.lv('PROFILE_VISIBILITY'), pg_temp.lv('VERIFICATION_STATUS'), pg_temp.lv('SOURCE_SYSTEM'), 1);
SELECT pg_temp.expect_true('multilingual (Telugu) name stored in UTF-8', $$SELECT EXISTS (SELECT 1 FROM profile.candidate_profile WHERE full_name = 'బి. కుమార్')$$);
SELECT pg_temp.expect_error('one live profile per user (uq_candidate_profile_user_id)', format($$INSERT INTO profile.candidate_profile (user_id, full_name, profile_visibility_id, verification_status_id, source_system_id, created_by) VALUES (2,'Dup',%s,%s,%s,1)$$, pg_temp.lv('PROFILE_VISIBILITY'), pg_temp.lv('VERIFICATION_STATUS'), pg_temp.lv('SOURCE_SYSTEM')));
SELECT pg_temp.expect_error('lookup of wrong type rejected (gender given a STATUS value)', format($$INSERT INTO profile.candidate_profile (user_id, full_name, gender_id, profile_visibility_id, verification_status_id, source_system_id, created_by) VALUES (4,'X',%s,%s,%s,%s,1)$$, pg_temp.lv('VERIFICATION_STATUS'), pg_temp.lv('PROFILE_VISIBILITY'), pg_temp.lv('VERIFICATION_STATUS'), pg_temp.lv('SOURCE_SYSTEM')));
SELECT pg_temp.expect_error('salary amount without currency rejected', $$UPDATE profile.candidate_profile SET current_salary_amount = 500000 WHERE user_id = 2$$);
SELECT pg_temp.expect_true('undisclosed salary stays NULL (not 0)', $$SELECT current_salary_amount IS NULL FROM profile.candidate_profile WHERE user_id = 2$$);
SELECT pg_temp.expect_error('contact needs email or phone', format($$INSERT INTO profile.candidate_contact (candidate_profile_id, contact_kind_id, created_by) SELECT id,%s,1 FROM profile.candidate_profile WHERE user_id=2$$, pg_temp.lv('CONTACT_KIND')));
SELECT pg_temp.expect_error('phone must be E.164', format($$INSERT INTO profile.candidate_contact (candidate_profile_id, contact_kind_id, phone, phone_country_id, created_by) SELECT id,%s,'9876543210',1,1 FROM profile.candidate_profile WHERE user_id=2$$, pg_temp.lv('CONTACT_KIND')));
SELECT pg_temp.expect_error('email must be lowercase', format($$INSERT INTO profile.candidate_contact (candidate_profile_id, contact_kind_id, email, created_by) SELECT id,%s,'A@B.com',1 FROM profile.candidate_profile WHERE user_id=2$$, pg_temp.lv('CONTACT_KIND')));
INSERT INTO profile.candidate_contact (candidate_profile_id, contact_kind_id, email, phone, phone_country_id, is_primary, created_by)
  SELECT id, pg_temp.lv('CONTACT_KIND'), 'asha@example.com', '+919876543210', 1, true, 1 FROM profile.candidate_profile WHERE user_id = 2;
SELECT pg_temp.expect_error('only one primary contact per kind', format($$INSERT INTO profile.candidate_contact (candidate_profile_id, contact_kind_id, email, is_primary, created_by) SELECT id,%s,'b@example.com',true,1 FROM profile.candidate_profile WHERE user_id=2$$, pg_temp.lv('CONTACT_KIND')));
SELECT pg_temp.expect_error('education end before start rejected', format($$INSERT INTO profile.candidate_education (candidate_profile_id, qualification_id, institution_name, start_date, end_date, created_by) SELECT id,1,'SVCE','2024-01-01','2023-01-01',1 FROM profile.candidate_profile WHERE user_id=2$$));
SELECT pg_temp.expect_error('current job cannot have an end date', format($$INSERT INTO profile.candidate_work_experience (candidate_profile_id, employer_name, job_title, employment_type_id, start_date, end_date, is_current, created_by) SELECT id,'A','B',%s,'2024-01-01','2024-06-01',true,1 FROM profile.candidate_profile WHERE user_id=2$$, pg_temp.lv('EMPLOYMENT_TYPE')));
INSERT INTO profile.candidate_skill (candidate_profile_id, skill_id, proficiency_id, created_by) SELECT id,1,pg_temp.lv('SKILL_PROFICIENCY'),1 FROM profile.candidate_profile WHERE user_id=2;
SELECT pg_temp.expect_error('duplicate skill per candidate rejected', format($$INSERT INTO profile.candidate_skill (candidate_profile_id, skill_id, proficiency_id, created_by) SELECT id,1,%s,1 FROM profile.candidate_profile WHERE user_id=2$$, pg_temp.lv('SKILL_PROFICIENCY')));
UPDATE profile.candidate_skill SET deleted_at = now();
SELECT pg_temp.expect_true('soft-deleted skill can be re-added', format($$WITH i AS (INSERT INTO profile.candidate_skill (candidate_profile_id, skill_id, proficiency_id, created_by) SELECT id,1,%s,1 FROM profile.candidate_profile WHERE user_id=2 RETURNING 1) SELECT count(*)=1 FROM i$$, pg_temp.lv('SKILL_PROFICIENCY')));
INSERT INTO profile.assessment (code, title, skill_id, max_score_value, created_by) VALUES ('PY1','Python basics',1,100,1);
SELECT pg_temp.expect_error('assessment score above maximum rejected', $$INSERT INTO profile.candidate_assessment_result (candidate_profile_id, assessment_id, score_value, taken_at, created_by) SELECT id,1,150,now(),1 FROM profile.candidate_profile WHERE user_id=2$$);
INSERT INTO profile.profile_completion_score (candidate_profile_id, score_percent, calculated_at, created_by) SELECT id,65.5,now(),1 FROM profile.candidate_profile WHERE user_id=2;
SELECT pg_temp.expect_true('completion score mirrored to candidate_profile.completion_pct', $$SELECT completion_pct = 65.5 FROM profile.candidate_profile WHERE user_id=2$$);
SELECT pg_temp.expect_error('append-only: UPDATE blocked', $$UPDATE profile.profile_completion_score SET score_percent = 1$$);
SELECT pg_temp.expect_error('append-only: DELETE blocked for app roles', $$DELETE FROM profile.profile_completion_score$$);
SELECT pg_temp.expect_error('completion above 100 rejected', $$UPDATE profile.candidate_profile SET completion_pct = 101$$);
INSERT INTO profile.profile_view_history (viewer_user_id, candidate_profile_id, viewed_at, view_source_id, created_by)
  SELECT 5, id, now(), pg_temp.lv('VIEW_SOURCE'), 5 FROM profile.candidate_profile WHERE user_id=2;
SELECT pg_temp.expect_true('view history routed into monthly partition', $$SELECT tableoid::regclass::text LIKE 'profile.part_profile_view_history_%' FROM profile.profile_view_history LIMIT 1$$);
SELECT pg_temp.expect_error('referral to self rejected', $$INSERT INTO profile.referral (referrer_user_id, referred_contact_hash, referred_user_id, status_id, referred_at, created_by) VALUES (2,'h',2,1,now(),1)$$);

-- ---------- Organisation and Account ----------
INSERT INTO organisation.account (account_name, status_id, billing_currency_code, billing_email, billing_country_id, created_by)
VALUES ('Acme Hiring', pg_temp.lv('ACCOUNT_STATUS'), 'INR', 'billing@acme.example', 1, 1);
INSERT INTO organisation.account (account_name, status_id, billing_currency_code, billing_email, billing_country_id, created_by)
VALUES ('Other Co', pg_temp.lv('ACCOUNT_STATUS'), 'INR', 'billing@other.example', 1, 1);
SELECT pg_temp.expect_true('account creation writes first status history row', $$SELECT count(*) = 2 AND bool_and(from_status_id IS NULL) FROM organisation.account_status_history$$);
UPDATE organisation.account SET status_id = pg_temp.lv('ACCOUNT_STATUS','v2'), updated_by = 1 WHERE id = 1;
SELECT pg_temp.expect_true('status change writes history automatically', $$SELECT count(*) = 1 FROM organisation.account_status_history WHERE account_id = 1 AND from_status_id IS NOT NULL$$);
SELECT pg_temp.expect_error('account_status_history is append-only', $$UPDATE organisation.account_status_history SET reason_text = 'x'$$);
SELECT pg_temp.expect_error('billing email must be lowercase', format($$INSERT INTO organisation.account (account_name, status_id, billing_currency_code, billing_email, billing_country_id, created_by) VALUES ('Z',%s,'INR','Bill@X.com',1,1)$$, pg_temp.lv('ACCOUNT_STATUS')));
SELECT pg_temp.expect_error('unknown currency rejected by FK', format($$INSERT INTO organisation.account (account_name, status_id, billing_currency_code, billing_email, billing_country_id, created_by) VALUES ('Z',%s,'XXX','b@x.com',1,1)$$, pg_temp.lv('ACCOUNT_STATUS')));

CREATE FUNCTION pg_temp.mkorg(p_name text, p_account bigint, p_parent bigint) RETURNS bigint LANGUAGE sql AS $$
  INSERT INTO organisation.organisation (account_id, parent_organisation_id, legal_name, display_name, organisation_kind_id, size_band_id, verification_status_id, country_id, status_id, created_by)
  VALUES (p_account, p_parent, p_name, p_name, pg_temp.lv('ORGANISATION_KIND'), pg_temp.lv('ORGANISATION_SIZE_BAND'), pg_temp.lv('VERIFICATION_STATUS'), 1, pg_temp.lv('ORGANISATION_STATUS'), 1) RETURNING id $$;
SELECT pg_temp.mkorg('Group', 1, NULL);   -- 1
SELECT pg_temp.mkorg('Division', 1, 1);   -- 2
SELECT pg_temp.mkorg('Team', 1, 2);       -- 3
SELECT pg_temp.mkorg('Rival', 2, NULL);   -- 4
SELECT pg_temp.expect_true('closure table: 3 self rows + 3 ancestor links', $$SELECT count(*) = 6 FROM organisation.organisation_hierarchy_path WHERE descendant_org_id IN (1,2,3)$$);
SELECT pg_temp.expect_true('team is depth 2 below group', $$SELECT depth = 2 FROM organisation.organisation_hierarchy_path WHERE ancestor_org_id = 1 AND descendant_org_id = 3$$);
SELECT pg_temp.expect_error('cycle rejected (group under its own descendant)', $$UPDATE organisation.organisation SET parent_organisation_id = 3 WHERE id = 1$$);
SELECT pg_temp.expect_error('parent from another account rejected', $$UPDATE organisation.organisation SET parent_organisation_id = 4 WHERE id = 3$$);
UPDATE organisation.organisation SET parent_organisation_id = 1 WHERE id = 3;
SELECT pg_temp.expect_true('moving a node re-parents the closure rows', $$SELECT depth = 1 FROM organisation.organisation_hierarchy_path WHERE ancestor_org_id = 1 AND descendant_org_id = 3 AND NOT EXISTS (SELECT 1 FROM organisation.organisation_hierarchy_path WHERE ancestor_org_id = 2 AND descendant_org_id = 3)$$);
SELECT pg_temp.expect_error('organisation cannot be its own parent', $$UPDATE organisation.organisation SET parent_organisation_id = id WHERE id = 1$$);

INSERT INTO organisation.recruiter_organisation_map (user_id, organisation_id, effective_from, effective_to, created_by) VALUES (6, 1, '2026-01-01', '2026-06-30', 1);
SELECT pg_temp.expect_error('overlapping recruiter mapping rejected (EXCLUDE)', $$INSERT INTO organisation.recruiter_organisation_map (user_id, organisation_id, effective_from, created_by) VALUES (6, 1, '2026-06-01', 1)$$);
SELECT pg_temp.expect_true('adjacent (non-overlapping) mapping accepted', $$WITH i AS (INSERT INTO organisation.recruiter_organisation_map (user_id, organisation_id, effective_from, created_by) VALUES (6, 1, '2026-07-01', 1) RETURNING 1) SELECT count(*) = 1 FROM i$$);
SELECT pg_temp.expect_error('mapping end before start rejected', $$INSERT INTO organisation.recruiter_organisation_map (user_id, organisation_id, effective_from, effective_to, created_by) VALUES (7, 1, '2026-02-01', '2026-01-01', 1)$$);
INSERT INTO organisation.account_administrator (account_id, user_id, admin_level_id, effective_from, created_by) VALUES (1, 7, pg_temp.lv('ACCOUNT_ADMIN_LEVEL'), '2026-01-01', 1);
SELECT pg_temp.expect_error('overlapping account-admin period rejected', format($$INSERT INTO organisation.account_administrator (account_id, user_id, admin_level_id, effective_from, created_by) VALUES (1, 7, %s, '2026-03-01', 1)$$, pg_temp.lv('ACCOUNT_ADMIN_LEVEL')));
INSERT INTO organisation.organisation_tax_identifier (organisation_id, country_id, identifier_type_id, encrypted_value, identifier_lookup_hash, verification_status_id, created_by)
  VALUES (1, 1, pg_temp.lv('TAX_IDENTIFIER_TYPE'), 'ENC(abc)', 'hash-1', pg_temp.lv('VERIFICATION_STATUS'), 1);
SELECT pg_temp.expect_error('same tax identifier cannot be registered twice', format($$INSERT INTO organisation.organisation_tax_identifier (organisation_id, country_id, identifier_type_id, encrypted_value, identifier_lookup_hash, verification_status_id, created_by) VALUES (4,1,%s,'ENC(x)','hash-1',%s,1)$$, pg_temp.lv('TAX_IDENTIFIER_TYPE'), pg_temp.lv('VERIFICATION_STATUS')));
SELECT pg_temp.expect_error('only one headquarters per organisation', format($$INSERT INTO organisation.organisation_location (organisation_id, address_line1, city_id, is_headquarters, created_by) VALUES (1,'a',1,true,1),(1,'b',1,true,1)$$));
SELECT pg_temp.expect_error('latitude without longitude rejected', $$INSERT INTO organisation.organisation_location (organisation_id, address_line1, city_id, latitude, created_by) VALUES (1,'a',1,15.8,1)$$);
INSERT INTO organisation.organisation_verification (organisation_id, verification_kind_id, outcome_id, requested_at, idempotency_key, created_by) VALUES (1, pg_temp.lv('VERIFICATION_KIND'), pg_temp.lv('VERIFICATION_OUTCOME'), now(), 'req-1', 1);
SELECT pg_temp.expect_error('duplicate verification event (idempotency key) rejected', format($$INSERT INTO organisation.organisation_verification (organisation_id, verification_kind_id, outcome_id, requested_at, idempotency_key, created_by) VALUES (1,%s,%s,now(),'req-1',1)$$, pg_temp.lv('VERIFICATION_KIND'), pg_temp.lv('VERIFICATION_OUTCOME')));

-- ---------- Audit trail (06) ----------
SELECT pg_temp.expect_true('sensitive tax-identifier change audited, ciphertext masked', $$SELECT count(*) >= 1 AND bool_and(NOT (after_json ? 'encrypted_value')) FROM administration.audit_event WHERE entity_table_name = 'organisation.organisation_tax_identifier'$$);
SELECT pg_temp.expect_true('recruiter mapping change audited', $$SELECT count(*) >= 2 FROM administration.audit_event WHERE entity_table_name = 'organisation.recruiter_organisation_map'$$);

-- ---------- Row-level security (05) ----------
INSERT INTO administration.block_entry (blocker_user_id, blocked_user_id) VALUES (3, 5);          -- candidate 3 blocks user 5 (employer)
INSERT INTO profile.candidate_education (candidate_profile_id, qualification_id, institution_name, start_date, created_by) SELECT id,1,'SVCE','2022-01-01',1 FROM profile.candidate_profile;
GRANT ALL ON ALL TABLES IN SCHEMA pg_temp TO PUBLIC;
SET LOCAL ROLE talentra_recruiter;
SELECT set_config('app.user_id','6',true);
SELECT pg_temp.expect_true('R1 recruiter sees only mapped organisation tree (Group, Division, Team), not Rival', $$SELECT count(*) = 3 AND NOT bool_or(display_name = 'Rival') FROM organisation.organisation$$);
SELECT pg_temp.expect_error('R3 recruiter cannot register a candidate', $$INSERT INTO profile.candidate_profile (user_id, full_name, profile_visibility_id, verification_status_id, source_system_id, created_by) VALUES (8,'Walk-in',1,1,1,6)$$);
SELECT pg_temp.expect_error('R3 recruiter cannot update a candidate', $$UPDATE profile.candidate_profile SET headline = 'hacked'$$);
SELECT pg_temp.expect_error('R4 recruiter cannot read candidate contact details', $$SELECT * FROM profile.candidate_contact$$);
SELECT pg_temp.expect_true('recruiter 6 (not blocked) sees both candidates', $$SELECT count(*) = 2 FROM profile.candidate_profile$$);
SELECT set_config('app.user_id','5',true);
SELECT pg_temp.expect_true('R2 blocked user 5 does not see candidate 3 (profile)', $$SELECT count(*) = 1 AND NOT bool_or(full_name = 'బి. కుమార్') FROM profile.candidate_profile$$);
SELECT pg_temp.expect_true('R2 blocked user 5 does not see candidate 3 (education child rows)', $$SELECT count(*) = 1 FROM profile.candidate_education$$);
RESET ROLE;
SET LOCAL ROLE talentra_employer;
SELECT set_config('app.user_id','7',true);
SELECT pg_temp.expect_error('R5 employer cannot read encrypted tax value', $$SELECT encrypted_value FROM organisation.organisation_tax_identifier$$);
SELECT pg_temp.expect_true('employer (account admin) reads tax identifier metadata of own orgs', $$SELECT count(*) = 1 FROM organisation.organisation_tax_identifier$$);
RESET ROLE;
SET LOCAL ROLE talentra_candidate;
SELECT set_config('app.user_id','2',true);
SELECT pg_temp.expect_true('candidate sees only own profile', $$SELECT count(*) = 1 FROM profile.candidate_profile$$);
SELECT pg_temp.expect_error('candidate cannot write for someone else', $$INSERT INTO profile.candidate_profile (user_id, full_name, profile_visibility_id, verification_status_id, source_system_id, created_by) VALUES (3,'Hijack',1,1,1,2)$$);
RESET ROLE;

SELECT CASE WHEN ok THEN 'PASS' ELSE 'FAIL' END AS result, label FROM t_result ORDER BY ok, label;
SELECT count(*) FILTER (WHERE ok) AS passed, count(*) FILTER (WHERE NOT ok) AS failed FROM t_result;
ROLLBACK;
