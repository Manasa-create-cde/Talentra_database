-- =====================================================================
-- Talentra | Member 2 | 06_audit_triggers.sql
-- Docket Section 3: "every sensitive action must be recorded in an audit trail".
-- Writes to administration.audit_event (owned by Member A). Run LAST, after Administration is seeded with the
-- lookup types AUDIT_ACTION and AUDIT_OUTCOME and the codes used below. Fails closed: if the action code is not
-- seeded, the sensitive change is rejected rather than going unrecorded.
-- Secrets (encrypted tax value, lookup hash, resume text, contact hash) are masked out of before/after JSON.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fn_audit_row_change() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = administration, master, public AS $$
DECLARE
  v_action bigint; v_outcome bigint; v_row jsonb; v_old jsonb; v_new jsonb;
  c_mask text[] := ARRAY['encrypted_value','identifier_lookup_hash','resume_text','contact_hash','referred_contact_hash'];
BEGIN
  SELECT lv.id INTO v_action  FROM master.lookup_value lv JOIN master.lookup_type lt ON lt.id = lv.lookup_type_id WHERE lt.code = 'AUDIT_ACTION'  AND lv.code = TG_ARGV[0];
  SELECT lv.id INTO v_outcome FROM master.lookup_value lv JOIN master.lookup_type lt ON lt.id = lv.lookup_type_id WHERE lt.code = 'AUDIT_OUTCOME' AND lv.code = 'success';
  IF v_action IS NULL OR v_outcome IS NULL THEN
    RAISE EXCEPTION 'audit lookup (AUDIT_ACTION=% / AUDIT_OUTCOME=success) is not seeded', TG_ARGV[0];
  END IF;
  v_old := CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE to_jsonb(OLD) - c_mask END;
  v_new := CASE WHEN TG_OP = 'DELETE' THEN NULL ELSE to_jsonb(NEW) - c_mask END;
  v_row := coalesce(v_new, v_old);
  INSERT INTO administration.audit_event (occurred_at, actor_user_id, action_id, entity_table_name, entity_id, outcome_id,
                                          request_id, before_json, after_json, created_by)
  VALUES (now(), public.fn_current_user_id(), v_action, TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, (v_row ->> 'id')::bigint, v_outcome,
          nullif(current_setting('app.request_id', true), ''), v_old, v_new,
          coalesce(public.fn_current_user_id(), (v_row ->> 'updated_by')::bigint, (v_row ->> 'created_by')::bigint));
  RETURN NULL;
END $$;

-- action codes expected in master.lookup_value (type AUDIT_ACTION): org_tax_identifier_change, org_verification_change,
-- recruiter_mapping_change, account_admin_change, account_change, org_change, candidate_profile_change
CREATE TRIGGER trg_organisation_tax_identifier_audit AFTER INSERT OR UPDATE OR DELETE ON organisation.organisation_tax_identifier
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('org_tax_identifier_change');
CREATE TRIGGER trg_organisation_verification_audit  AFTER INSERT OR UPDATE OR DELETE ON organisation.organisation_verification
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('org_verification_change');
CREATE TRIGGER trg_recruiter_organisation_map_audit AFTER INSERT OR UPDATE OR DELETE ON organisation.recruiter_organisation_map
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('recruiter_mapping_change');
CREATE TRIGGER trg_account_administrator_audit      AFTER INSERT OR UPDATE OR DELETE ON organisation.account_administrator
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('account_admin_change');
CREATE TRIGGER trg_account_audit                    AFTER INSERT OR UPDATE OF status_id, deleted_at, manager_user_id OR DELETE ON organisation.account
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('account_change');
CREATE TRIGGER trg_organisation_audit               AFTER UPDATE OF verification_status_id, status_id, parent_organisation_id, deleted_at ON organisation.organisation
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('org_change');
CREATE TRIGGER trg_candidate_profile_audit          AFTER UPDATE OF profile_visibility_id, verification_status_id, deleted_at ON profile.candidate_profile
  FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row_change('candidate_profile_change');
