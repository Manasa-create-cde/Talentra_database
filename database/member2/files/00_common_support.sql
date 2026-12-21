-- =====================================================================
-- Talentra | Member 2 | 00_common_support.sql
-- Engine: PostgreSQL 14+ (tested on 16).  Run FIRST (needs a superuser or
-- a role allowed to CREATE EXTENSION).
-- Shared helpers used by the Profile and Organisation modules.
-- Conventions: surrogate key = BIGINT identity (BY DEFAULT, so seeding and
-- legacy migration can supply ids); all timestamps TIMESTAMPTZ (UTC);
-- all FKs ON UPDATE RESTRICT / ON DELETE RESTRICT (soft delete is used instead).
-- =====================================================================
CREATE EXTENSION IF NOT EXISTS btree_gist;   -- needed by EXCLUDE (no overlapping periods)
CREATE EXTENSION IF NOT EXISTS pg_trgm;      -- fuzzy name search indexes

CREATE SCHEMA IF NOT EXISTS profile;
CREATE SCHEMA IF NOT EXISTS organisation;

-- Database roles used by the access layer (see 05_security_rls.sql). NOLOGIN: the app maps users to these.
DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['talentra_admin','talentra_candidate','talentra_employer','talentra_recruiter',
                           'talentra_consultant','talentra_retention']
  LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('CREATE ROLE %I NOLOGIN', r); END IF;
  END LOOP;
END $$;

-- keeps updated_at honest; updated_by must be supplied by the application
CREATE OR REPLACE FUNCTION public.fn_touch_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- append-only guard (Rule groups 4 and 10). Only the retention role may DELETE (purge by policy);
-- UPDATE is never allowed. Prefer DROP PARTITION for partitioned logs.
CREATE OR REPLACE FUNCTION public.fn_block_modification() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' AND current_user = 'talentra_retention' THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION '%.% is append-only: % is not allowed (add a correcting row instead)', TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP
    USING ERRCODE = 'restrict_violation';
END $$;

-- creates the monthly partition  part_<table>_<yyyymm>  for a range-partitioned table
CREATE OR REPLACE FUNCTION public.fn_create_monthly_partition(p_parent regclass, p_month date) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
  v_schema text; v_table text; v_from date := date_trunc('month', p_month)::date; v_name text;
BEGIN
  SELECT n.nspname, c.relname INTO v_schema, v_table FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = p_parent;
  v_name := format('part_%s_%s', v_table, to_char(v_from, 'YYYYMM'));
  EXECUTE format('CREATE TABLE IF NOT EXISTS %I.%I PARTITION OF %s FOR VALUES FROM (%L) TO (%L)',
                 v_schema, v_name, p_parent, v_from::timestamptz, (v_from + interval '1 month')::timestamptz);
  RETURN v_schema || '.' || v_name;
END $$;
