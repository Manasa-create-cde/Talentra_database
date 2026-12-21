-- =====================================================================
-- Talentra | Member 2 | 04_lookup_type_guards.sql
-- Rule group 3 (Enumeration): a plain FK to master.lookup_value would accept a value of the WRONG type
-- (e.g. a gender id in a status column). These triggers check that the lookup_value belongs to the
-- lookup_type named for the column.  The type codes below are the proposed ones - the Master data owner must
-- seed master.lookup_type with the same codes (or edit the codes in this file). Run after master data is seeded.
-- Bulk seeding: DISABLE TRIGGER ... lookup_guard for the load, then run the validation query at the end of this file.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fn_assert_lookup_type() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  i int := 0; v_col text; v_code text; v_id bigint; v_ok boolean; v_new jsonb := to_jsonb(NEW);
BEGIN
  WHILE i < TG_NARGS LOOP
    v_col := TG_ARGV[i]; v_code := TG_ARGV[i+1]; v_id := nullif(v_new ->> v_col, '')::bigint; i := i + 2;
    IF v_id IS NOT NULL THEN
      SELECT EXISTS (SELECT 1 FROM master.lookup_value lv JOIN master.lookup_type lt ON lt.id = lv.lookup_type_id
                      WHERE lv.id = v_id AND lt.code = v_code) INTO v_ok;
      IF NOT v_ok THEN
        RAISE EXCEPTION '%.%: lookup_value % is not of lookup_type %', TG_TABLE_SCHEMA, v_col, v_id, v_code USING ERRCODE = 'check_violation';
      END IF;
    END IF;
  END LOOP;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_candidate_profile_lookup_guard BEFORE INSERT OR UPDATE OF gender_id, profile_visibility_id, verification_status_id, source_system_id ON profile.candidate_profile FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('gender_id', 'GENDER', 'profile_visibility_id', 'PROFILE_VISIBILITY', 'verification_status_id', 'VERIFICATION_STATUS', 'source_system_id', 'SOURCE_SYSTEM');
CREATE TRIGGER trg_candidate_contact_lookup_guard BEFORE INSERT OR UPDATE OF contact_kind_id ON profile.candidate_contact FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('contact_kind_id', 'CONTACT_KIND');
CREATE TRIGGER trg_candidate_address_lookup_guard BEFORE INSERT OR UPDATE OF address_kind_id, geo_source_id ON profile.candidate_address FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('address_kind_id', 'ADDRESS_KIND', 'geo_source_id', 'GEO_SOURCE');
CREATE TRIGGER trg_candidate_work_experience_lookup_guard BEFORE INSERT OR UPDATE OF employment_type_id ON profile.candidate_work_experience FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('employment_type_id', 'EMPLOYMENT_TYPE');
CREATE TRIGGER trg_candidate_skill_lookup_guard BEFORE INSERT OR UPDATE OF proficiency_id ON profile.candidate_skill FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('proficiency_id', 'SKILL_PROFICIENCY');
CREATE TRIGGER trg_candidate_language_lookup_guard BEFORE INSERT OR UPDATE OF proficiency_id ON profile.candidate_language FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('proficiency_id', 'LANGUAGE_PROFICIENCY');
CREATE TRIGGER trg_course_enrolment_lookup_guard BEFORE INSERT OR UPDATE OF status_id ON profile.course_enrolment FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('status_id', 'COURSE_ENROLMENT_STATUS');
CREATE TRIGGER trg_profile_view_history_lookup_guard BEFORE INSERT OR UPDATE OF view_source_id ON profile.profile_view_history FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('view_source_id', 'VIEW_SOURCE');
CREATE TRIGGER trg_candidate_activity_log_lookup_guard BEFORE INSERT OR UPDATE OF activity_kind_id ON profile.candidate_activity_log FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('activity_kind_id', 'ACTIVITY_KIND');
CREATE TRIGGER trg_candidate_bookmark_lookup_guard BEFORE INSERT OR UPDATE OF bookmark_kind_id ON profile.candidate_bookmark FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('bookmark_kind_id', 'BOOKMARK_KIND');
CREATE TRIGGER trg_referral_lookup_guard BEFORE INSERT OR UPDATE OF status_id ON profile.referral FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('status_id', 'REFERRAL_STATUS');
CREATE TRIGGER trg_account_lookup_guard BEFORE INSERT OR UPDATE OF status_id ON organisation.account FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('status_id', 'ACCOUNT_STATUS');
CREATE TRIGGER trg_account_status_history_lookup_guard BEFORE INSERT OR UPDATE OF from_status_id, to_status_id ON organisation.account_status_history FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('from_status_id', 'ACCOUNT_STATUS', 'to_status_id', 'ACCOUNT_STATUS');
CREATE TRIGGER trg_account_administrator_lookup_guard BEFORE INSERT OR UPDATE OF admin_level_id ON organisation.account_administrator FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('admin_level_id', 'ACCOUNT_ADMIN_LEVEL');
CREATE TRIGGER trg_organisation_lookup_guard BEFORE INSERT OR UPDATE OF organisation_kind_id, size_band_id, verification_status_id, status_id ON organisation.organisation FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('organisation_kind_id', 'ORGANISATION_KIND', 'size_band_id', 'ORGANISATION_SIZE_BAND', 'verification_status_id', 'VERIFICATION_STATUS', 'status_id', 'ORGANISATION_STATUS');
CREATE TRIGGER trg_organisation_location_lookup_guard BEFORE INSERT OR UPDATE OF geo_source_id ON organisation.organisation_location FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('geo_source_id', 'GEO_SOURCE');
CREATE TRIGGER trg_organisation_tax_identifier_lookup_guard BEFORE INSERT OR UPDATE OF identifier_type_id, verification_status_id ON organisation.organisation_tax_identifier FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('identifier_type_id', 'TAX_IDENTIFIER_TYPE', 'verification_status_id', 'VERIFICATION_STATUS');
CREATE TRIGGER trg_organisation_verification_lookup_guard BEFORE INSERT OR UPDATE OF verification_kind_id, outcome_id, failure_reason_id ON organisation.organisation_verification FOR EACH ROW EXECUTE FUNCTION public.fn_assert_lookup_type('verification_kind_id', 'VERIFICATION_KIND', 'outcome_id', 'VERIFICATION_OUTCOME', 'failure_reason_id', 'VERIFICATION_FAILURE_REASON');

-- Lookup types this module needs in master.lookup_type (code list):
-- ACCOUNT_ADMIN_LEVEL, ACCOUNT_STATUS, ACTIVITY_KIND, ADDRESS_KIND, BOOKMARK_KIND, CONTACT_KIND, COURSE_ENROLMENT_STATUS, EMPLOYMENT_TYPE, GENDER, GEO_SOURCE, LANGUAGE_PROFICIENCY, ORGANISATION_KIND, ORGANISATION_SIZE_BAND, ORGANISATION_STATUS, PROFILE_VISIBILITY, REFERRAL_STATUS, SKILL_PROFICIENCY, SOURCE_SYSTEM, TAX_IDENTIFIER_TYPE, VERIFICATION_FAILURE_REASON, VERIFICATION_KIND, VERIFICATION_OUTCOME, VERIFICATION_STATUS, VIEW_SOURCE

-- Validation after a bulk load (should return 0 rows):
-- SELECT 'candidate_profile.gender_id' AS col, count(*) FROM profile.candidate_profile p JOIN master.lookup_value lv ON lv.id = p.gender_id
--   JOIN master.lookup_type lt ON lt.id = lv.lookup_type_id WHERE lt.code <> 'GENDER';
