-- =====================================================================
-- Talentra | Member 2 | 03_integration_fks.sql
-- Cross-module foreign keys that point at tables owned by other members.
-- Run AFTER the Jobs and Applications module (jobs.job_requirement) exists.
-- =====================================================================
ALTER TABLE profile.saved_job ADD CONSTRAINT fk_saved_job_job_requirement_id FOREIGN KEY (job_requirement_id) REFERENCES jobs.job_requirement (id) ON UPDATE RESTRICT ON DELETE RESTRICT;
ALTER TABLE profile.candidate_bookmark ADD CONSTRAINT fk_candidate_bookmark_job_requirement_id FOREIGN KEY (job_requirement_id) REFERENCES jobs.job_requirement (id) ON UPDATE RESTRICT ON DELETE RESTRICT;
-- (their FK indexes idx_saved_job_job_requirement_id / idx_candidate_bookmark_job_requirement_id are already created in 02_profile_schema.sql)

-- Needed by Member A (Administration): block_entry.blocked_org_id -> organisation.organisation.id
-- ALTER TABLE administration.block_entry ADD CONSTRAINT fk_block_entry_blocked_org_id
--   FOREIGN KEY (blocked_org_id) REFERENCES organisation.organisation (id) ON UPDATE RESTRICT ON DELETE RESTRICT;
-- Needed by Member C / Jobs: jobs.job_requirement.organisation_id -> organisation.organisation.id (and sourcing, billing, licensing)
