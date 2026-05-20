-- ============================================================
-- Drops every table in reverse-FK order. Idempotent — safe to
-- run anytime, no-ops on tables that don't exist.
-- ============================================================
-- Useful when a reload gets stuck with:
--   "Could not drop object 'dbo.X' because it is referenced
--    by a FOREIGN KEY constraint."
--
-- Normally you don't need this — schema.sql already drops these
-- tables at the top before recreating. But if you want to wipe
-- the DB without recreating (e.g. to inspect a clean state),
-- run this on its own.

IF OBJECT_ID('dbo.assessment_answers', 'U') IS NOT NULL DROP TABLE dbo.assessment_answers;
IF OBJECT_ID('dbo.picklist_answers',   'U') IS NOT NULL DROP TABLE dbo.picklist_answers;
IF OBJECT_ID('dbo.tool_questions',     'U') IS NOT NULL DROP TABLE dbo.tool_questions;
IF OBJECT_ID('dbo.assessments',        'U') IS NOT NULL DROP TABLE dbo.assessments;
IF OBJECT_ID('dbo.questions',          'U') IS NOT NULL DROP TABLE dbo.questions;
IF OBJECT_ID('dbo.assessment_tools',   'U') IS NOT NULL DROP TABLE dbo.assessment_tools;
IF OBJECT_ID('dbo.assessors',          'U') IS NOT NULL DROP TABLE dbo.assessors;
IF OBJECT_ID('dbo.intakes',            'U') IS NOT NULL DROP TABLE dbo.intakes;
IF OBJECT_ID('dbo.clinic_visits',      'U') IS NOT NULL DROP TABLE dbo.clinic_visits;
IF OBJECT_ID('dbo.patients',           'U') IS NOT NULL DROP TABLE dbo.patients;
