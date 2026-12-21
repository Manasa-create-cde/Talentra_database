-- =====================================================================
-- Talentra | Member 2 | 05_security_rls.sql
-- Docket Section 3: privileges are enforced IN THE DATABASE (roles + GRANT + row-level security), not only in the UI.
-- Run after Administration (administration.block_entry) exists.
-- The access layer connects as one of the talentra_* roles (SET ROLE) and, per request/transaction, runs
--     SELECT set_config('app.user_id', '<user_account.id>', true);
-- Table owner / migration role is NOT subject to RLS (no FORCE), so seeding and DDL are unaffected.
--
-- Rules implemented here
--   R1  Recruiter sees only organisations mapped to them today (effective-dated map + hierarchy).
--   R2  A candidate can block employers/recruiters/consultants; a blocked party gets NO row from candidate_profile
--       or any child table (same predicate everywhere, via profile.fn_is_blocked_from).
--   R3  Recruiters/employers/consultants have no INSERT/UPDATE privilege on candidate tables (cannot register or edit
--       candidates); a candidate can only write rows that belong to their own profile.
--   R4  Candidate contact details and resume files are NOT readable by external roles; they are released only by the
--       credit-charging download function owned by the Billing module (profile_download_event).
--   R5  Tax identifiers: ciphertext column is hidden from every role except talentra_admin (column-level GRANT).
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fn_current_user_id() RETURNS bigint LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.user_id', true), '')::bigint $$;

-- organisations (and their descendants) the current user may act for today: recruiter mapping + active account admin
CREATE OR REPLACE FUNCTION organisation.fn_current_organisation_ids() RETURNS SETOF bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = organisation, public AS $$
  SELECT h.descendant_org_id
    FROM recruiter_organisation_map m
    JOIN organisation_hierarchy_path h ON h.ancestor_org_id = m.organisation_id
   WHERE m.user_id = public.fn_current_user_id() AND m.deleted_at IS NULL
     AND CURRENT_DATE >= m.effective_from AND (m.effective_to IS NULL OR CURRENT_DATE <= m.effective_to)
  UNION
  SELECT o.id
    FROM account_administrator aa JOIN organisation o ON o.account_id = aa.account_id AND o.deleted_at IS NULL
   WHERE aa.user_id = public.fn_current_user_id() AND aa.deleted_at IS NULL
     AND CURRENT_DATE >= aa.effective_from AND (aa.effective_to IS NULL OR CURRENT_DATE <= aa.effective_to)
$$;

CREATE OR REPLACE FUNCTION organisation.fn_current_account_ids() RETURNS SETOF bigint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = organisation, public AS $$
  SELECT aa.account_id FROM account_administrator aa
   WHERE aa.user_id = public.fn_current_user_id() AND aa.deleted_at IS NULL
     AND CURRENT_DATE >= aa.effective_from AND (aa.effective_to IS NULL OR CURRENT_DATE <= aa.effective_to)
$$;

-- TRUE when the candidate (identified by user id) has an active block against the current user or any org they act for
CREATE OR REPLACE FUNCTION profile.fn_is_blocked_from(p_candidate_user_id bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = administration, organisation, public AS $$
  SELECT EXISTS (
    SELECT 1 FROM administration.block_entry b
     WHERE b.blocker_user_id = p_candidate_user_id AND b.unblocked_at IS NULL AND b.deleted_at IS NULL
       AND (b.blocked_user_id = public.fn_current_user_id()
            OR b.blocked_org_id IN (SELECT organisation.fn_current_organisation_ids())))
$$;

-- ------------------------------ privileges ------------------------------
GRANT USAGE ON SCHEMA profile, organisation TO talentra_admin, talentra_candidate, talentra_employer, talentra_recruiter, talentra_consultant, talentra_retention;
GRANT ALL ON ALL TABLES IN SCHEMA profile, organisation TO talentra_admin;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA profile, organisation TO talentra_admin, talentra_candidate, talentra_employer, talentra_recruiter, talentra_consultant;
GRANT SELECT, DELETE ON profile.profile_view_history, profile.candidate_activity_log, profile.candidate_search_history, profile.profile_completion_score,
      organisation.account_status_history TO talentra_retention;

-- candidate: reads/writes own data (no DELETE: removal is soft delete = UPDATE deleted_at)
GRANT SELECT, INSERT, UPDATE ON profile.candidate_profile, profile.candidate_contact, profile.candidate_address, profile.candidate_education,
      profile.candidate_work_experience, profile.candidate_skill, profile.candidate_language, profile.candidate_project,
      profile.resume_version, profile.candidate_assessment_result, profile.course_enrolment, profile.saved_job TO talentra_candidate;
GRANT SELECT, INSERT ON profile.candidate_activity_log, profile.candidate_search_history, profile.profile_completion_score TO talentra_candidate;
GRANT SELECT ON profile.profile_view_history, profile.resume_template, profile.assessment, profile.course TO talentra_candidate;
GRANT SELECT, INSERT, UPDATE ON profile.referral TO talentra_candidate;

-- employer / recruiter / consultant: READ ONLY on candidate data (R3); own bookmarks; may log profile views
GRANT SELECT ON profile.candidate_profile, profile.candidate_education, profile.candidate_work_experience, profile.candidate_skill,
      profile.candidate_language, profile.candidate_project, profile.candidate_assessment_result, profile.assessment TO talentra_employer, talentra_recruiter, talentra_consultant;
GRANT SELECT, INSERT ON profile.profile_view_history TO talentra_employer, talentra_recruiter, talentra_consultant;
GRANT SELECT, INSERT, UPDATE ON profile.candidate_bookmark TO talentra_employer, talentra_recruiter, talentra_consultant;

-- organisation side
GRANT SELECT ON organisation.organisation, organisation.organisation_location, organisation.organisation_hierarchy_path TO talentra_candidate, talentra_consultant, talentra_recruiter, talentra_employer;
GRANT SELECT ON organisation.recruiter_organisation_map TO talentra_recruiter, talentra_employer;
GRANT UPDATE ON organisation.organisation TO talentra_employer;
GRANT INSERT, UPDATE ON organisation.organisation_location TO talentra_employer;
GRANT INSERT, UPDATE ON organisation.recruiter_organisation_map TO talentra_employer;
GRANT SELECT, INSERT, UPDATE ON organisation.organisation_verification TO talentra_employer;
GRANT SELECT, UPDATE ON organisation.account, organisation.account_administrator TO talentra_employer;
GRANT SELECT ON organisation.account_status_history TO talentra_employer;
-- R5: column-level grant on tax identifiers - the encrypted value is never granted to the application roles
GRANT SELECT (id, organisation_id, country_id, identifier_type_id, verification_status_id, verified_at, created_at, updated_at, deleted_at)
  ON organisation.organisation_tax_identifier TO talentra_employer;
GRANT INSERT (organisation_id, country_id, identifier_type_id, encrypted_value, identifier_lookup_hash, verification_status_id, created_by)
  ON organisation.organisation_tax_identifier TO talentra_employer;

-- ------------------------------ RLS: candidate_profile ------------------------------
ALTER TABLE profile.candidate_profile ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_candidate_self  ON profile.candidate_profile FOR ALL TO talentra_candidate
  USING (user_id = public.fn_current_user_id()) WITH CHECK (user_id = public.fn_current_user_id());
CREATE POLICY p_external_read   ON profile.candidate_profile FOR SELECT TO talentra_employer, talentra_recruiter, talentra_consultant
  USING (deleted_at IS NULL AND NOT profile.fn_is_blocked_from(user_id));
CREATE POLICY p_admin_all       ON profile.candidate_profile FOR ALL TO talentra_admin, talentra_retention USING (true) WITH CHECK (true);

-- ------------------------------ RLS: child tables (same predicate through the parent) ------------------------------
DO $$
DECLARE t text;
BEGIN
  -- candidate writes only rows of their own profile (parent policy filters the EXISTS)
  FOREACH t IN ARRAY ARRAY['candidate_contact','candidate_address','candidate_education','candidate_work_experience','candidate_skill',
                           'candidate_language','candidate_project','resume_version','candidate_assessment_result','course_enrolment'] LOOP
    EXECUTE format('ALTER TABLE profile.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY p_candidate_own ON profile.%I FOR ALL TO talentra_candidate
                    USING (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = %I.candidate_profile_id))
                    WITH CHECK (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = %I.candidate_profile_id))', t, t, t);
    EXECUTE format('CREATE POLICY p_admin_all ON profile.%I FOR ALL TO talentra_admin, talentra_retention USING (true) WITH CHECK (true)', t);
  END LOOP;
  -- external roles: visible child rows only for profiles they are allowed to see (R2); contact/address/resume excluded (R4)
  FOREACH t IN ARRAY ARRAY['candidate_education','candidate_work_experience','candidate_skill','candidate_language','candidate_project','candidate_assessment_result'] LOOP
    EXECUTE format('CREATE POLICY p_external_read ON profile.%I FOR SELECT TO talentra_employer, talentra_recruiter, talentra_consultant
                    USING (deleted_at IS NULL AND EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = %I.candidate_profile_id))', t, t);
  END LOOP;
END $$;

-- own-row tables
ALTER TABLE profile.saved_job ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_candidate_own ON profile.saved_job FOR ALL TO talentra_candidate
  USING (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = saved_job.candidate_profile_id))
  WITH CHECK (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = saved_job.candidate_profile_id));
CREATE POLICY p_admin_all ON profile.saved_job FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE profile.candidate_bookmark ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_owner ON profile.candidate_bookmark FOR ALL TO talentra_employer, talentra_recruiter, talentra_consultant
  USING (owner_user_id = public.fn_current_user_id())
  WITH CHECK (owner_user_id = public.fn_current_user_id() AND EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = candidate_bookmark.candidate_profile_id));
CREATE POLICY p_admin_all ON profile.candidate_bookmark FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE profile.referral ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_referrer ON profile.referral FOR ALL TO talentra_candidate
  USING (referrer_user_id = public.fn_current_user_id()) WITH CHECK (referrer_user_id = public.fn_current_user_id());
CREATE POLICY p_admin_all ON profile.referral FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE profile.profile_view_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_viewer_insert ON profile.profile_view_history FOR INSERT TO talentra_employer, talentra_recruiter, talentra_consultant
  WITH CHECK (viewer_user_id = public.fn_current_user_id() AND created_by = public.fn_current_user_id()
              AND EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = profile_view_history.candidate_profile_id));
CREATE POLICY p_viewer_read ON profile.profile_view_history FOR SELECT TO talentra_employer, talentra_recruiter, talentra_consultant
  USING (viewer_user_id = public.fn_current_user_id());
CREATE POLICY p_candidate_read ON profile.profile_view_history FOR SELECT TO talentra_candidate
  USING (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = profile_view_history.candidate_profile_id));
CREATE POLICY p_admin_all ON profile.profile_view_history FOR ALL TO talentra_admin, talentra_retention USING (true) WITH CHECK (true);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['candidate_activity_log','candidate_search_history','profile_completion_score'] LOOP
    EXECUTE format('ALTER TABLE profile.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY p_candidate_own ON profile.%I FOR ALL TO talentra_candidate
                    USING (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = %I.candidate_profile_id))
                    WITH CHECK (EXISTS (SELECT 1 FROM profile.candidate_profile p WHERE p.id = %I.candidate_profile_id))', t, t, t);
    EXECUTE format('CREATE POLICY p_admin_all ON profile.%I FOR ALL TO talentra_admin, talentra_retention USING (true) WITH CHECK (true)', t);
  END LOOP;
END $$;

-- ------------------------------ RLS: organisation side (R1) ------------------------------
ALTER TABLE organisation.organisation ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_public_read  ON organisation.organisation FOR SELECT TO talentra_candidate, talentra_consultant USING (deleted_at IS NULL);
CREATE POLICY p_member_read  ON organisation.organisation FOR SELECT TO talentra_recruiter, talentra_employer
  USING (deleted_at IS NULL AND id IN (SELECT organisation.fn_current_organisation_ids()));
CREATE POLICY p_member_write ON organisation.organisation FOR UPDATE TO talentra_employer
  USING (id IN (SELECT organisation.fn_current_organisation_ids())) WITH CHECK (id IN (SELECT organisation.fn_current_organisation_ids()));
CREATE POLICY p_admin_all    ON organisation.organisation FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE organisation.organisation_location ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_public_read  ON organisation.organisation_location FOR SELECT TO talentra_candidate, talentra_consultant USING (deleted_at IS NULL);
CREATE POLICY p_member_read  ON organisation.organisation_location FOR SELECT TO talentra_recruiter, talentra_employer
  USING (deleted_at IS NULL AND organisation_id IN (SELECT organisation.fn_current_organisation_ids()));
CREATE POLICY p_member_write ON organisation.organisation_location FOR ALL TO talentra_employer
  USING (organisation_id IN (SELECT organisation.fn_current_organisation_ids())) WITH CHECK (organisation_id IN (SELECT organisation.fn_current_organisation_ids()));
CREATE POLICY p_admin_all    ON organisation.organisation_location FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['organisation_tax_identifier','organisation_verification'] LOOP
    EXECUTE format('ALTER TABLE organisation.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('CREATE POLICY p_member ON organisation.%I FOR ALL TO talentra_employer
                    USING (organisation_id IN (SELECT organisation.fn_current_organisation_ids()))
                    WITH CHECK (organisation_id IN (SELECT organisation.fn_current_organisation_ids()))', t);
    EXECUTE format('CREATE POLICY p_admin_all ON organisation.%I FOR ALL TO talentra_admin USING (true) WITH CHECK (true)', t);
  END LOOP;
END $$;

ALTER TABLE organisation.recruiter_organisation_map ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_self_read    ON organisation.recruiter_organisation_map FOR SELECT TO talentra_recruiter USING (user_id = public.fn_current_user_id());
CREATE POLICY p_member       ON organisation.recruiter_organisation_map FOR ALL TO talentra_employer
  USING (organisation_id IN (SELECT organisation.fn_current_organisation_ids())) WITH CHECK (organisation_id IN (SELECT organisation.fn_current_organisation_ids()));
CREATE POLICY p_admin_all    ON organisation.recruiter_organisation_map FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE organisation.account ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_admin_user   ON organisation.account FOR ALL TO talentra_employer
  USING (id IN (SELECT organisation.fn_current_account_ids())) WITH CHECK (id IN (SELECT organisation.fn_current_account_ids()));
CREATE POLICY p_admin_all    ON organisation.account FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE organisation.account_administrator ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_admin_user   ON organisation.account_administrator FOR ALL TO talentra_employer
  USING (account_id IN (SELECT organisation.fn_current_account_ids())) WITH CHECK (account_id IN (SELECT organisation.fn_current_account_ids()));
CREATE POLICY p_admin_all    ON organisation.account_administrator FOR ALL TO talentra_admin USING (true) WITH CHECK (true);

ALTER TABLE organisation.account_status_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY p_admin_user   ON organisation.account_status_history FOR SELECT TO talentra_employer USING (account_id IN (SELECT organisation.fn_current_account_ids()));
CREATE POLICY p_admin_all    ON organisation.account_status_history FOR ALL TO talentra_admin, talentra_retention USING (true) WITH CHECK (true);
