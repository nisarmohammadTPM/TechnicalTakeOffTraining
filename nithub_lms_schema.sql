-- =====================================================================================
--  NITHUB LMS — COMPLETE DATABASE SCHEMA
--  Target   : PostgreSQL 14+
--  Conventions
--    * UUID primary keys (gen_random_uuid)
--    * TIMESTAMPTZ everywhere; created_at / updated_at on mutable tables (auto trigger)
--    * deleted_at = soft delete for user-facing master data
--    * Money = NUMERIC(12,2) + currency (default INR); GST-ready invoices
--    * Secrets (passwords, tokens, OTPs) are stored only as hashes
--
--  MODULES
--    00. Extensions, schema, helpers
--    01. Identity & Authentication (users, sessions, OAuth, OTP, MFA, login audit)
--    02. Authorization (RBAC: roles, permissions)
--    03. Files / Media assets
--    04. Organisation (locations / centres)
--    05. Profiles (candidate, trainer, staff, addresses, KYC documents, skills)
--    06. Catalogue (categories, catalogues, courses, modules, lessons, learning paths)
--    07. Online Labs (templates, allocations, instances, usage)
--    08. Batches & Live Classes (batches, trainers, sessions, attendance, materials)
--    09. Commerce (payment plans, coupons, cart, orders)
--    10. Enrollment & Progress (enrollments, transfers, waitlist, lesson progress)
--    11. Payments & Installments (installments, mandates/autopay, payments,
--        allocations, refunds, invoices, gateway webhooks, trainer payouts)
--    12. Assessments (question bank, quizzes/exams, attempts) & Assignments
--    13. Projects platform (projects, milestones, teams, submissions, reviews)
--    14. Certificates
--    15. Engagement (reviews, feedback, announcements, discussions)
--    16. Notifications & Support tickets
--    17. CRM / Leads (admin & sales team)
--    18. Placements (companies, jobs, applications)
--    19. Administration (audit logs, settings)
--    20. Triggers, views, helper functions, seed data
-- =====================================================================================

BEGIN;

-- =====================================================================================
-- 00. EXTENSIONS, SCHEMA, HELPERS
-- =====================================================================================
CREATE EXTENSION IF NOT EXISTS pgcrypto;  -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS citext;    -- case-insensitive email

-- !! RE-RUN SAFETY: this drops the whole "lms" schema (all LMS tables AND their data)
-- !! and rebuilds it from scratch. Fine for first install / dev resets.
-- !! Remove this line once you have real data — use migrations from then on.
DROP SCHEMA IF EXISTS lms CASCADE;

CREATE SCHEMA lms;
-- "extensions" is where Supabase installs citext/pgcrypto; harmless elsewhere
SET search_path = lms, public, extensions;

CREATE OR REPLACE FUNCTION lms.set_updated_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- ---------- Enumerated types ----------
CREATE TYPE user_status          AS ENUM ('pending_verification','active','suspended','deactivated');
CREATE TYPE account_type         AS ENUM ('candidate','trainer','staff');
CREATE TYPE token_purpose        AS ENUM ('email_verification','phone_verification','password_reset','login_otp','mfa_challenge','invite');
CREATE TYPE mfa_type             AS ENUM ('totp','sms','email');
CREATE TYPE oauth_provider       AS ENUM ('google','microsoft','github','linkedin','apple');
CREATE TYPE approval_status      AS ENUM ('pending','under_review','approved','rejected','suspended');
CREATE TYPE gender_type          AS ENUM ('male','female','other','prefer_not_to_say');
CREATE TYPE document_type        AS ENUM ('id_proof','address_proof','education_certificate','experience_letter','resume','pan','photo','other');
CREATE TYPE asset_visibility     AS ENUM ('public','private','enrolled_only');
CREATE TYPE course_level         AS ENUM ('beginner','intermediate','advanced','all_levels');
CREATE TYPE delivery_mode        AS ENUM ('self_paced','live_online','classroom','hybrid');
CREATE TYPE publish_status       AS ENUM ('draft','in_review','published','archived');
CREATE TYPE lesson_type          AS ENUM ('video','document','text','quiz','assignment','lab','live_session','project','scorm','external_link');
CREATE TYPE lab_provider         AS ENUM ('docker','kubernetes','aws','azure','gcp','vm','jupyter','external');
CREATE TYPE lab_instance_status  AS ENUM ('requested','provisioning','running','paused','stopped','expired','failed','terminated');
CREATE TYPE batch_status         AS ENUM ('planned','open_for_enrollment','enrollment_closed','in_progress','completed','cancelled');
CREATE TYPE batch_mode           AS ENUM ('online','offline','hybrid');
CREATE TYPE session_status       AS ENUM ('scheduled','live','completed','cancelled','rescheduled');
CREATE TYPE meeting_provider     AS ENUM ('zoom','google_meet','ms_teams','in_house','in_person');
CREATE TYPE attendance_status    AS ENUM ('present','absent','late','excused');
CREATE TYPE plan_type            AS ENUM ('full_payment','installment');
CREATE TYPE interval_unit        AS ENUM ('day','week','month');
CREATE TYPE discount_type        AS ENUM ('percent','flat');
CREATE TYPE order_status         AS ENUM ('created','pending_payment','partially_paid','paid','cancelled','failed','refunded','partially_refunded');
CREATE TYPE enrollment_source    AS ENUM ('purchase','admin_assigned','scholarship','free','corporate','trial');
CREATE TYPE enrollment_status    AS ENUM ('pending_payment','active','on_hold','completed','dropped','expired','transferred');
CREATE TYPE progress_status      AS ENUM ('not_started','in_progress','completed');
CREATE TYPE installment_status   AS ENUM ('upcoming','due','partially_paid','paid','overdue','waived','cancelled');
CREATE TYPE payment_gateway      AS ENUM ('razorpay','stripe','payu','cashfree','phonepe','paypal','manual');
CREATE TYPE payment_method       AS ENUM ('card','upi','netbanking','wallet','emi','upi_autopay','emandate','bank_transfer','cash','cheque');
CREATE TYPE payment_status       AS ENUM ('initiated','pending','authorized','captured','failed','refunded','partially_refunded','cancelled');
CREATE TYPE mandate_status       AS ENUM ('created','authenticated','active','paused','cancelled','expired','failed');
CREATE TYPE refund_status        AS ENUM ('requested','approved','rejected','processing','processed','failed');
CREATE TYPE invoice_status       AS ENUM ('draft','issued','cancelled','credit_note');
CREATE TYPE payout_status        AS ENUM ('pending','approved','processing','paid','on_hold','rejected');
CREATE TYPE assessment_type      AS ENUM ('practice_quiz','graded_quiz','mid_term','final_exam','coding_test','mock_interview');
CREATE TYPE question_type        AS ENUM ('mcq_single','mcq_multiple','true_false','fill_blank','short_answer','long_answer','coding','matching');
CREATE TYPE difficulty_level     AS ENUM ('easy','medium','hard');
CREATE TYPE attempt_status       AS ENUM ('in_progress','submitted','auto_submitted','graded','abandoned');
CREATE TYPE submission_status    AS ENUM ('draft','submitted','late','under_review','resubmit_requested','graded','rejected');
CREATE TYPE project_status       AS ENUM ('not_started','in_progress','submitted','under_review','approved','rejected');
CREATE TYPE moderation_status    AS ENUM ('pending','approved','rejected','hidden');
CREATE TYPE announcement_scope   AS ENUM ('global','course','batch','role');
CREATE TYPE notification_channel AS ENUM ('in_app','email','sms','whatsapp','push');
CREATE TYPE notification_status  AS ENUM ('queued','sent','delivered','read','failed');
CREATE TYPE ticket_status        AS ENUM ('open','in_progress','awaiting_customer','resolved','closed');
CREATE TYPE ticket_priority      AS ENUM ('low','medium','high','urgent');
CREATE TYPE ticket_category      AS ENUM ('technical','payment','course_content','lab','certificate','account','other');
CREATE TYPE lead_status          AS ENUM ('new','contacted','interested','counselling_scheduled','follow_up','converted','not_interested','lost');
CREATE TYPE lead_source          AS ENUM ('website','walk_in','referral','social_media','google_ads','event','partner','phone','other');
CREATE TYPE job_status           AS ENUM ('draft','open','closed','filled');
CREATE TYPE application_status   AS ENUM ('applied','shortlisted','interview_scheduled','offered','hired','rejected','withdrawn');


-- =====================================================================================
-- 01. IDENTITY & AUTHENTICATION
-- =====================================================================================
CREATE TABLE users (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  account_type        account_type NOT NULL,              -- primary persona; fine-grained access via RBAC
  email               CITEXT NOT NULL,
  phone               VARCHAR(20),
  password_hash       TEXT,                                -- NULL for OAuth-only accounts (argon2/bcrypt)
  first_name          VARCHAR(100) NOT NULL,
  last_name           VARCHAR(100),
  display_name        VARCHAR(150),
  avatar_url          TEXT,
  status              user_status NOT NULL DEFAULT 'pending_verification',
  email_verified_at   TIMESTAMPTZ,
  phone_verified_at   TIMESTAMPTZ,
  mfa_enabled         BOOLEAN NOT NULL DEFAULT FALSE,
  timezone            VARCHAR(64) NOT NULL DEFAULT 'Asia/Kolkata',
  locale              VARCHAR(10) NOT NULL DEFAULT 'en-IN',
  last_login_at       TIMESTAMPTZ,
  failed_login_count  INT NOT NULL DEFAULT 0,
  locked_until        TIMESTAMPTZ,
  password_changed_at TIMESTAMPTZ,
  marketing_opt_in    BOOLEAN NOT NULL DEFAULT FALSE,
  terms_accepted_at   TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at          TIMESTAMPTZ
);
CREATE UNIQUE INDEX ux_users_email ON users(email) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX ux_users_phone ON users(phone) WHERE deleted_at IS NULL AND phone IS NOT NULL;
CREATE INDEX ix_users_type_status ON users(account_type, status);

CREATE TABLE user_oauth_accounts (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider          oauth_provider NOT NULL,
  provider_user_id  VARCHAR(255) NOT NULL,
  provider_email    CITEXT,
  access_token_enc  TEXT,                 -- encrypted at app layer
  refresh_token_enc TEXT,
  token_expires_at  TIMESTAMPTZ,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (provider, provider_user_id)
);

CREATE TABLE auth_sessions (                 -- refresh-token / device sessions
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  refresh_token_hash TEXT NOT NULL UNIQUE,
  device_name        VARCHAR(150),
  user_agent         TEXT,
  ip_address         INET,
  last_active_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at         TIMESTAMPTZ NOT NULL,
  revoked_at         TIMESTAMPTZ,
  revoked_reason     VARCHAR(100),
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_auth_sessions_user ON auth_sessions(user_id) WHERE revoked_at IS NULL;

CREATE TABLE verification_tokens (           -- email verify, OTP, password reset, invites
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      UUID REFERENCES users(id) ON DELETE CASCADE,
  purpose      token_purpose NOT NULL,
  target       VARCHAR(255) NOT NULL,        -- email or phone the token was sent to
  token_hash   TEXT NOT NULL,
  attempts     SMALLINT NOT NULL DEFAULT 0,
  max_attempts SMALLINT NOT NULL DEFAULT 5,
  expires_at   TIMESTAMPTZ NOT NULL,
  consumed_at  TIMESTAMPTZ,
  ip_address   INET,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_verif_tokens_lookup ON verification_tokens(target, purpose) WHERE consumed_at IS NULL;

CREATE TABLE user_mfa_factors (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  factor_type    mfa_type NOT NULL,
  secret_enc     TEXT,                       -- encrypted TOTP secret
  backup_codes_hash TEXT[],
  is_primary     BOOLEAN NOT NULL DEFAULT FALSE,
  verified_at    TIMESTAMPTZ,
  last_used_at   TIMESTAMPTZ,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE login_attempts (
  id             BIGSERIAL PRIMARY KEY,
  user_id        UUID REFERENCES users(id) ON DELETE SET NULL,
  identifier     VARCHAR(255) NOT NULL,       -- email/phone typed
  success        BOOLEAN NOT NULL,
  failure_reason VARCHAR(100),
  method         VARCHAR(30) NOT NULL DEFAULT 'password',  -- password / otp / oauth
  ip_address     INET,
  user_agent     TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_login_attempts_identifier ON login_attempts(identifier, created_at DESC);


-- =====================================================================================
-- 02. AUTHORIZATION (RBAC)
-- =====================================================================================
CREATE TABLE roles (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code        VARCHAR(50) NOT NULL UNIQUE,     -- super_admin, admin, trainer, candidate ...
  name        VARCHAR(100) NOT NULL,
  description TEXT,
  is_system   BOOLEAN NOT NULL DEFAULT FALSE,  -- system roles cannot be deleted
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE permissions (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code        VARCHAR(100) NOT NULL UNIQUE,    -- e.g. course.create, payment.refund
  module      VARCHAR(50) NOT NULL,
  description TEXT
);

CREATE TABLE role_permissions (
  role_id       UUID NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  permission_id UUID NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
  PRIMARY KEY (role_id, permission_id)
);

CREATE TABLE user_roles (
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role_id    UUID NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
  granted_by UUID REFERENCES users(id),
  granted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ,
  PRIMARY KEY (user_id, role_id)
);


-- =====================================================================================
-- 03. FILES / MEDIA ASSETS  (videos, PDFs, recordings, resumes, submissions...)
-- =====================================================================================
CREATE TABLE media_assets (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  storage_provider VARCHAR(30) NOT NULL DEFAULT 's3',   -- s3 / gcs / azure / vimeo / mux
  bucket           VARCHAR(255),
  storage_key      TEXT NOT NULL,
  original_name    VARCHAR(255),
  mime_type        VARCHAR(150),
  size_bytes       BIGINT,
  duration_seconds INT,                                 -- for video/audio
  checksum_sha256  CHAR(64),
  visibility       asset_visibility NOT NULL DEFAULT 'private',
  transcoding_status VARCHAR(30),                       -- pending/ready/failed for video
  streaming_url    TEXT,                                -- HLS/DASH manifest
  thumbnail_url    TEXT,
  metadata         JSONB NOT NULL DEFAULT '{}',
  uploaded_by      UUID REFERENCES users(id) ON DELETE SET NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at       TIMESTAMPTZ
);
CREATE INDEX ix_media_assets_uploader ON media_assets(uploaded_by);


-- =====================================================================================
-- 04. ORGANISATION — Nithub centres / branches (for classroom & hybrid batches)
-- =====================================================================================
CREATE TABLE locations (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code         VARCHAR(30) NOT NULL UNIQUE,
  name         VARCHAR(150) NOT NULL,
  address_line1 VARCHAR(255),
  address_line2 VARCHAR(255),
  city         VARCHAR(100),
  state        VARCHAR(100),
  state_code   VARCHAR(5),                 -- GST place-of-supply
  postal_code  VARCHAR(15),
  country      CHAR(2) NOT NULL DEFAULT 'IN',
  gstin        VARCHAR(20),
  phone        VARCHAR(20),
  is_active    BOOLEAN NOT NULL DEFAULT TRUE,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE classrooms (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  location_id UUID NOT NULL REFERENCES locations(id) ON DELETE CASCADE,
  name        VARCHAR(100) NOT NULL,
  capacity    INT NOT NULL CHECK (capacity > 0),
  facilities  JSONB NOT NULL DEFAULT '[]',   -- ["projector","lab_pcs"]
  is_active   BOOLEAN NOT NULL DEFAULT TRUE,
  UNIQUE (location_id, name)
);


-- =====================================================================================
-- 05. PROFILES
-- =====================================================================================
CREATE TABLE skills (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name       VARCHAR(100) NOT NULL UNIQUE,
  slug       VARCHAR(120) NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE candidate_profiles (
  user_id              UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  candidate_code       VARCHAR(30) UNIQUE,                 -- NIT-2026-000123
  date_of_birth        DATE,
  gender               gender_type,
  highest_qualification VARCHAR(100),
  specialization       VARCHAR(150),
  institution          VARCHAR(200),
  graduation_year      SMALLINT,
  current_status       VARCHAR(30),                        -- student / working / job_seeker
  current_company      VARCHAR(200),
  experience_years     NUMERIC(4,1),
  resume_asset_id      UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  linkedin_url         TEXT,
  github_url           TEXT,
  portfolio_url        TEXT,
  guardian_name        VARCHAR(150),
  guardian_phone       VARCHAR(20),
  emergency_contact    VARCHAR(20),
  referral_code        VARCHAR(20) UNIQUE,
  referred_by_user_id  UUID REFERENCES users(id) ON DELETE SET NULL,
  how_did_you_hear     VARCHAR(100),
  career_goals         TEXT,
  placement_opt_in     BOOLEAN NOT NULL DEFAULT TRUE,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE candidate_skills (
  user_id     UUID NOT NULL REFERENCES candidate_profiles(user_id) ON DELETE CASCADE,
  skill_id    UUID NOT NULL REFERENCES skills(id) ON DELETE CASCADE,
  proficiency SMALLINT CHECK (proficiency BETWEEN 1 AND 5),
  verified    BOOLEAN NOT NULL DEFAULT FALSE,     -- verified via assessment
  PRIMARY KEY (user_id, skill_id)
);

CREATE TABLE trainer_profiles (
  user_id            UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  trainer_code       VARCHAR(30) UNIQUE,
  headline           VARCHAR(200),
  bio                TEXT,
  years_experience   NUMERIC(4,1),
  current_designation VARCHAR(150),
  current_company    VARCHAR(200),
  linkedin_url       TEXT,
  intro_video_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  employment_type    VARCHAR(30) NOT NULL DEFAULT 'freelance',  -- full_time / part_time / freelance
  compensation_model VARCHAR(30) NOT NULL DEFAULT 'per_hour',   -- per_hour / per_batch / revenue_share / salary
  hourly_rate        NUMERIC(10,2),
  revenue_share_pct  NUMERIC(5,2),
  preferred_mode     batch_mode,
  home_location_id   UUID REFERENCES locations(id) ON DELETE SET NULL,
  approval_status    approval_status NOT NULL DEFAULT 'pending',
  approved_by        UUID REFERENCES users(id),
  approved_at        TIMESTAMPTZ,
  rejection_reason   TEXT,
  rating_avg         NUMERIC(3,2) NOT NULL DEFAULT 0,
  rating_count       INT NOT NULL DEFAULT 0,
  pan_number_enc     TEXT,                                 -- encrypted
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_trainer_profiles_approval ON trainer_profiles(approval_status);

CREATE TABLE trainer_skills (
  trainer_id  UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE CASCADE,
  skill_id    UUID NOT NULL REFERENCES skills(id) ON DELETE CASCADE,
  years       NUMERIC(4,1),
  is_primary  BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (trainer_id, skill_id)
);

CREATE TABLE trainer_availability (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trainer_id  UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE CASCADE,
  day_of_week SMALLINT NOT NULL CHECK (day_of_week BETWEEN 0 AND 6),   -- 0 = Sunday
  start_time  TIME NOT NULL,
  end_time    TIME NOT NULL,
  mode        batch_mode,
  CHECK (end_time > start_time)
);

CREATE TABLE trainer_unavailability (     -- leave / blocked dates
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trainer_id UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE CASCADE,
  starts_at  TIMESTAMPTZ NOT NULL,
  ends_at    TIMESTAMPTZ NOT NULL,
  reason     VARCHAR(255),
  CHECK (ends_at > starts_at)
);

CREATE TABLE trainer_bank_accounts (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trainer_id          UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE CASCADE,
  account_holder_name VARCHAR(150) NOT NULL,
  account_number_enc  TEXT NOT NULL,      -- encrypted
  account_last4       CHAR(4) NOT NULL,
  ifsc_code           VARCHAR(15),
  bank_name           VARCHAR(150),
  upi_id              VARCHAR(100),
  is_primary          BOOLEAN NOT NULL DEFAULT TRUE,
  verified_at         TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE staff_profiles (               -- Nithub admin / ops / sales / finance team
  user_id       UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  employee_code VARCHAR(30) NOT NULL UNIQUE,
  department    VARCHAR(100),               -- academics / sales / finance / support / ops
  designation   VARCHAR(100),
  location_id   UUID REFERENCES locations(id) ON DELETE SET NULL,
  reports_to    UUID REFERENCES users(id) ON DELETE SET NULL,
  joined_on     DATE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE user_addresses (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  label         VARCHAR(30) NOT NULL DEFAULT 'home',   -- home / billing / work
  line1         VARCHAR(255) NOT NULL,
  line2         VARCHAR(255),
  city          VARCHAR(100) NOT NULL,
  state         VARCHAR(100) NOT NULL,
  state_code    VARCHAR(5),
  postal_code   VARCHAR(15) NOT NULL,
  country       CHAR(2) NOT NULL DEFAULT 'IN',
  is_default    BOOLEAN NOT NULL DEFAULT FALSE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE user_documents (               -- KYC / trainer verification / candidate docs
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  doc_type        document_type NOT NULL,
  asset_id        UUID NOT NULL REFERENCES media_assets(id),
  document_number_enc TEXT,
  status          approval_status NOT NULL DEFAULT 'pending',
  reviewed_by     UUID REFERENCES users(id),
  reviewed_at     TIMESTAMPTZ,
  remarks         TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_user_documents_user ON user_documents(user_id);


-- =====================================================================================
-- 06. CATALOGUE — categories, catalogues, courses, curriculum
-- =====================================================================================
CREATE TABLE categories (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_id   UUID REFERENCES categories(id) ON DELETE SET NULL,
  name        VARCHAR(120) NOT NULL,
  slug        VARCHAR(140) NOT NULL UNIQUE,
  description TEXT,
  icon_url    TEXT,
  sort_order  INT NOT NULL DEFAULT 0,
  is_active   BOOLEAN NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE catalogs (                    -- curated, marketable catalogues ("Data Science Programs")
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name           VARCHAR(150) NOT NULL,
  slug           VARCHAR(170) NOT NULL UNIQUE,
  description    TEXT,
  banner_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  brochure_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  is_featured    BOOLEAN NOT NULL DEFAULT FALSE,
  status         publish_status NOT NULL DEFAULT 'draft',
  sort_order     INT NOT NULL DEFAULT 0,
  created_by     UUID REFERENCES users(id),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE tags (
  id   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name VARCHAR(60) NOT NULL UNIQUE,
  slug VARCHAR(80) NOT NULL UNIQUE
);

-- Lab templates are defined before courses so lessons can reference them
CREATE TABLE lab_templates (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name                 VARCHAR(150) NOT NULL,
  slug                 VARCHAR(170) NOT NULL UNIQUE,
  description          TEXT,
  provider             lab_provider NOT NULL,
  image_ref            TEXT,                  -- docker image / AMI / VM snapshot / notebook image
  tech_stack           JSONB NOT NULL DEFAULT '[]',   -- ["python3.12","jupyter","pandas"]
  resources            JSONB NOT NULL DEFAULT '{}',   -- {"cpu":2,"memory_gb":4,"disk_gb":20,"gpu":0}
  ports                JSONB NOT NULL DEFAULT '[]',
  startup_script       TEXT,
  instructions_md      TEXT,
  validation_script    TEXT,                  -- auto-check lab completion
  max_session_minutes  INT NOT NULL DEFAULT 120,
  idle_timeout_minutes INT NOT NULL DEFAULT 20,
  cost_per_hour        NUMERIC(10,4),         -- internal cost tracking
  is_active            BOOLEAN NOT NULL DEFAULT TRUE,
  created_by           UUID REFERENCES users(id),
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE courses (
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code                 VARCHAR(30) NOT NULL UNIQUE,         -- NIT-FSD-101
  title                VARCHAR(255) NOT NULL,
  slug                 VARCHAR(275) NOT NULL UNIQUE,
  subtitle             VARCHAR(300),
  short_description    VARCHAR(500),
  description          TEXT,
  category_id          UUID REFERENCES categories(id) ON DELETE SET NULL,
  level                course_level NOT NULL DEFAULT 'all_levels',
  delivery_mode        delivery_mode NOT NULL DEFAULT 'live_online',
  language             VARCHAR(30) NOT NULL DEFAULT 'English',
  duration_hours       NUMERIC(6,1),
  duration_weeks       SMALLINT,
  access_validity_days INT,                                 -- NULL = lifetime access
  learning_outcomes    JSONB NOT NULL DEFAULT '[]',
  requirements         JSONB NOT NULL DEFAULT '[]',
  target_audience      JSONB NOT NULL DEFAULT '[]',
  thumbnail_asset_id   UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  promo_video_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  brochure_asset_id    UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  currency             CHAR(3) NOT NULL DEFAULT 'INR',
  list_price           NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (list_price >= 0),
  sale_price           NUMERIC(12,2) CHECK (sale_price >= 0),
  gst_rate             NUMERIC(5,2) NOT NULL DEFAULT 18.00,
  hsn_sac_code         VARCHAR(10) DEFAULT '999293',        -- SAC for commercial training
  is_free              BOOLEAN NOT NULL DEFAULT FALSE,
  has_certificate      BOOLEAN NOT NULL DEFAULT TRUE,
  has_labs             BOOLEAN NOT NULL DEFAULT FALSE,
  has_placement_support BOOLEAN NOT NULL DEFAULT FALSE,
  completion_threshold_pct NUMERIC(5,2) NOT NULL DEFAULT 80,   -- progress needed for certificate
  min_attendance_pct   NUMERIC(5,2) NOT NULL DEFAULT 75,
  status               publish_status NOT NULL DEFAULT 'draft',
  is_featured          BOOLEAN NOT NULL DEFAULT FALSE,
  rating_avg           NUMERIC(3,2) NOT NULL DEFAULT 0,
  rating_count         INT NOT NULL DEFAULT 0,
  enrollment_count     INT NOT NULL DEFAULT 0,
  seo                  JSONB NOT NULL DEFAULT '{}',          -- meta title / description / keywords
  version              INT NOT NULL DEFAULT 1,
  created_by           UUID REFERENCES users(id),
  reviewed_by          UUID REFERENCES users(id),
  published_at         TIMESTAMPTZ,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at           TIMESTAMPTZ,
  CHECK (sale_price IS NULL OR sale_price <= list_price)
);
CREATE INDEX ix_courses_category ON courses(category_id) WHERE deleted_at IS NULL;
CREATE INDEX ix_courses_status ON courses(status) WHERE deleted_at IS NULL;

CREATE TABLE catalog_courses (
  catalog_id UUID NOT NULL REFERENCES catalogs(id) ON DELETE CASCADE,
  course_id  UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  sort_order INT NOT NULL DEFAULT 0,
  PRIMARY KEY (catalog_id, course_id)
);

CREATE TABLE course_tags (
  course_id UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  tag_id    UUID NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (course_id, tag_id)
);

CREATE TABLE course_skills (
  course_id UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  skill_id  UUID NOT NULL REFERENCES skills(id) ON DELETE CASCADE,
  PRIMARY KEY (course_id, skill_id)
);

CREATE TABLE course_prerequisites (
  course_id              UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  prerequisite_course_id UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  is_mandatory           BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (course_id, prerequisite_course_id),
  CHECK (course_id <> prerequisite_course_id)
);

CREATE TABLE course_trainers (              -- trainers who author / are eligible to teach a course
  course_id  UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  trainer_id UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE CASCADE,
  role       VARCHAR(30) NOT NULL DEFAULT 'instructor',   -- author / instructor / mentor
  PRIMARY KEY (course_id, trainer_id)
);

CREATE TABLE course_faqs (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id  UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  question   TEXT NOT NULL,
  answer     TEXT NOT NULL,
  sort_order INT NOT NULL DEFAULT 0
);

CREATE TABLE course_modules (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id         UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  title             VARCHAR(255) NOT NULL,
  description       TEXT,
  sort_order        INT NOT NULL DEFAULT 0,
  unlock_after_days INT,                          -- drip content
  is_published      BOOLEAN NOT NULL DEFAULT TRUE,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_course_modules_course ON course_modules(course_id, sort_order);

CREATE TABLE lessons (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  module_id        UUID NOT NULL REFERENCES course_modules(id) ON DELETE CASCADE,
  title            VARCHAR(255) NOT NULL,
  lesson_type      lesson_type NOT NULL,
  content_md       TEXT,                           -- for text lessons
  video_asset_id   UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  document_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  external_url     TEXT,
  lab_template_id  UUID REFERENCES lab_templates(id) ON DELETE SET NULL,
  duration_minutes INT,
  is_preview       BOOLEAN NOT NULL DEFAULT FALSE,  -- free preview for visitors
  is_mandatory     BOOLEAN NOT NULL DEFAULT TRUE,
  is_downloadable  BOOLEAN NOT NULL DEFAULT FALSE,
  sort_order       INT NOT NULL DEFAULT 0,
  is_published     BOOLEAN NOT NULL DEFAULT TRUE,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_lessons_module ON lessons(module_id, sort_order);

CREATE TABLE lesson_resources (             -- extra downloadable materials per lesson
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lesson_id    UUID NOT NULL REFERENCES lessons(id) ON DELETE CASCADE,
  title        VARCHAR(255) NOT NULL,
  asset_id     UUID REFERENCES media_assets(id) ON DELETE CASCADE,
  external_url TEXT,
  sort_order   INT NOT NULL DEFAULT 0,
  CHECK (asset_id IS NOT NULL OR external_url IS NOT NULL)
);

CREATE TABLE learning_paths (               -- multi-course career tracks
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title           VARCHAR(255) NOT NULL,
  slug            VARCHAR(275) NOT NULL UNIQUE,
  description     TEXT,
  thumbnail_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  bundle_price    NUMERIC(12,2),
  currency        CHAR(3) NOT NULL DEFAULT 'INR',
  status          publish_status NOT NULL DEFAULT 'draft',
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE learning_path_courses (
  learning_path_id UUID NOT NULL REFERENCES learning_paths(id) ON DELETE CASCADE,
  course_id        UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  sort_order       INT NOT NULL DEFAULT 0,
  is_optional      BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (learning_path_id, course_id)
);


-- =====================================================================================
-- 08. BATCHES & LIVE CLASSES
-- =====================================================================================
CREATE TABLE batches (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id           UUID NOT NULL REFERENCES courses(id) ON DELETE RESTRICT,
  code                VARCHAR(40) NOT NULL UNIQUE,          -- FSD-JAN26-WKND-01
  name                VARCHAR(200) NOT NULL,
  mode                batch_mode NOT NULL DEFAULT 'online',
  location_id         UUID REFERENCES locations(id) ON DELETE SET NULL,
  classroom_id        UUID REFERENCES classrooms(id) ON DELETE SET NULL,
  start_date          DATE NOT NULL,
  end_date            DATE,
  schedule_pattern    JSONB NOT NULL DEFAULT '{}',  -- {"days":["SAT","SUN"],"start":"10:00","end":"13:00"}
  timezone            VARCHAR(64) NOT NULL DEFAULT 'Asia/Kolkata',
  capacity            INT NOT NULL CHECK (capacity > 0),
  min_strength        INT NOT NULL DEFAULT 1,
  enrolled_count      INT NOT NULL DEFAULT 0,
  enrollment_opens_at TIMESTAMPTZ,
  enrollment_closes_at TIMESTAMPTZ,
  price_override      NUMERIC(12,2),                -- batch-specific price (NULL = course price)
  status              batch_status NOT NULL DEFAULT 'planned',
  whatsapp_group_url  TEXT,
  notes               TEXT,
  created_by          UUID REFERENCES users(id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at          TIMESTAMPTZ,
  CHECK (end_date IS NULL OR end_date >= start_date),
  CHECK (enrolled_count <= capacity)
);
CREATE INDEX ix_batches_course_status ON batches(course_id, status);
CREATE INDEX ix_batches_start ON batches(start_date);

CREATE TABLE batch_trainers (
  batch_id    UUID NOT NULL REFERENCES batches(id) ON DELETE CASCADE,
  trainer_id  UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE RESTRICT,
  role        VARCHAR(30) NOT NULL DEFAULT 'lead',   -- lead / co_trainer / mentor / teaching_assistant
  assigned_by UUID REFERENCES users(id),
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed_at  TIMESTAMPTZ,
  PRIMARY KEY (batch_id, trainer_id)
);
CREATE INDEX ix_batch_trainers_trainer ON batch_trainers(trainer_id);

CREATE TABLE batch_sessions (               -- each live / classroom class
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id           UUID NOT NULL REFERENCES batches(id) ON DELETE CASCADE,
  lesson_id          UUID REFERENCES lessons(id) ON DELETE SET NULL,     -- topic covered
  trainer_id         UUID REFERENCES trainer_profiles(user_id) ON DELETE SET NULL,
  session_no         INT,
  title              VARCHAR(255) NOT NULL,
  agenda             TEXT,
  starts_at          TIMESTAMPTZ NOT NULL,
  ends_at            TIMESTAMPTZ NOT NULL,
  meeting_provider   meeting_provider NOT NULL DEFAULT 'zoom',
  meeting_url        TEXT,
  meeting_external_id VARCHAR(255),
  meeting_passcode_enc TEXT,
  classroom_id       UUID REFERENCES classrooms(id) ON DELETE SET NULL,
  recording_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  status             session_status NOT NULL DEFAULT 'scheduled',
  rescheduled_from   UUID REFERENCES batch_sessions(id) ON DELETE SET NULL,
  cancel_reason      TEXT,
  trainer_notes      TEXT,
  actual_started_at  TIMESTAMPTZ,
  actual_ended_at    TIMESTAMPTZ,
  created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at)
);
CREATE INDEX ix_batch_sessions_batch_time ON batch_sessions(batch_id, starts_at);
CREATE INDEX ix_batch_sessions_trainer_time ON batch_sessions(trainer_id, starts_at);

CREATE TABLE session_attendance (
  session_id       UUID NOT NULL REFERENCES batch_sessions(id) ON DELETE CASCADE,
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status           attendance_status NOT NULL,
  joined_at        TIMESTAMPTZ,
  left_at          TIMESTAMPTZ,
  duration_minutes INT,
  source           VARCHAR(20) NOT NULL DEFAULT 'manual',  -- manual / zoom_sync / qr / biometric
  marked_by        UUID REFERENCES users(id),
  remarks          VARCHAR(255),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (session_id, user_id)
);
CREATE INDEX ix_session_attendance_user ON session_attendance(user_id);

CREATE TABLE batch_materials (               -- trainer-uploaded notes, slides, code per batch
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id     UUID NOT NULL REFERENCES batches(id) ON DELETE CASCADE,
  session_id   UUID REFERENCES batch_sessions(id) ON DELETE SET NULL,
  title        VARCHAR(255) NOT NULL,
  description  TEXT,
  asset_id     UUID REFERENCES media_assets(id) ON DELETE CASCADE,
  external_url TEXT,
  visible_from TIMESTAMPTZ NOT NULL DEFAULT now(),
  is_downloadable BOOLEAN NOT NULL DEFAULT TRUE,
  uploaded_by  UUID REFERENCES users(id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (asset_id IS NOT NULL OR external_url IS NOT NULL)
);
CREATE INDEX ix_batch_materials_batch ON batch_materials(batch_id);

CREATE TABLE material_access_logs (          -- who viewed / downloaded what
  id          BIGSERIAL PRIMARY KEY,
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  asset_id    UUID NOT NULL REFERENCES media_assets(id) ON DELETE CASCADE,
  action      VARCHAR(20) NOT NULL,          -- view / download / stream
  ip_address  INET,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_material_access_user ON material_access_logs(user_id, created_at DESC);


-- =====================================================================================
-- 09. COMMERCE — payment plans, coupons, cart, orders
-- =====================================================================================
CREATE TABLE payment_plans (                 -- full payment or installment structure per course/batch
  id                       UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name                     VARCHAR(150) NOT NULL,         -- "3 monthly installments"
  plan_type                plan_type NOT NULL,
  course_id                UUID REFERENCES courses(id) ON DELETE CASCADE,
  batch_id                 UUID REFERENCES batches(id) ON DELETE CASCADE,
  currency                 CHAR(3) NOT NULL DEFAULT 'INR',
  total_amount             NUMERIC(12,2) NOT NULL CHECK (total_amount >= 0),  -- incl. any plan surcharge
  down_payment_amount      NUMERIC(12,2) NOT NULL DEFAULT 0,
  installment_count        SMALLINT NOT NULL DEFAULT 1 CHECK (installment_count >= 1),
  interval_unit            interval_unit NOT NULL DEFAULT 'month',
  interval_value           SMALLINT NOT NULL DEFAULT 1,
  grace_period_days        SMALLINT NOT NULL DEFAULT 3,
  late_fee_type            discount_type,
  late_fee_value           NUMERIC(10,2) NOT NULL DEFAULT 0,
  suspend_access_after_days SMALLINT NOT NULL DEFAULT 7,   -- overdue days before access goes on_hold
  autopay_required         BOOLEAN NOT NULL DEFAULT FALSE,
  is_active                BOOLEAN NOT NULL DEFAULT TRUE,
  valid_from               TIMESTAMPTZ,
  valid_to                 TIMESTAMPTZ,
  created_by               UUID REFERENCES users(id),
  created_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at               TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (course_id IS NOT NULL OR batch_id IS NOT NULL),
  CHECK (down_payment_amount <= total_amount)
);

CREATE TABLE payment_plan_installments (     -- template rows; copied into order_installments at checkout
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id         UUID NOT NULL REFERENCES payment_plans(id) ON DELETE CASCADE,
  seq_no          SMALLINT NOT NULL CHECK (seq_no >= 1),
  label           VARCHAR(100),                  -- "Registration", "Installment 2"
  amount          NUMERIC(12,2) NOT NULL CHECK (amount > 0),
  due_offset_days INT NOT NULL DEFAULT 0,        -- days from enrollment / batch start
  offset_anchor   VARCHAR(20) NOT NULL DEFAULT 'order_date',  -- order_date / batch_start
  UNIQUE (plan_id, seq_no)
);

CREATE TABLE coupons (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code              CITEXT NOT NULL UNIQUE,
  description       VARCHAR(255),
  discount_type     discount_type NOT NULL,
  discount_value    NUMERIC(10,2) NOT NULL CHECK (discount_value > 0),
  max_discount      NUMERIC(12,2),
  min_order_amount  NUMERIC(12,2) NOT NULL DEFAULT 0,
  valid_from        TIMESTAMPTZ NOT NULL DEFAULT now(),
  valid_to          TIMESTAMPTZ,
  usage_limit       INT,                        -- total across all users
  per_user_limit    INT NOT NULL DEFAULT 1,
  times_used        INT NOT NULL DEFAULT 0,
  applies_to_all    BOOLEAN NOT NULL DEFAULT TRUE,
  first_order_only  BOOLEAN NOT NULL DEFAULT FALSE,
  is_active         BOOLEAN NOT NULL DEFAULT TRUE,
  created_by        UUID REFERENCES users(id),
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (discount_type <> 'percent' OR discount_value <= 100)
);

CREATE TABLE coupon_courses (                 -- when applies_to_all = false
  coupon_id UUID NOT NULL REFERENCES coupons(id) ON DELETE CASCADE,
  course_id UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  PRIMARY KEY (coupon_id, course_id)
);

CREATE TABLE carts (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  coupon_id  UUID REFERENCES coupons(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE cart_items (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cart_id         UUID NOT NULL REFERENCES carts(id) ON DELETE CASCADE,
  course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  batch_id        UUID REFERENCES batches(id) ON DELETE SET NULL,
  payment_plan_id UUID REFERENCES payment_plans(id) ON DELETE SET NULL,
  added_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (cart_id, course_id)
);

CREATE TABLE wishlists (
  user_id   UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  course_id UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  added_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, course_id)
);

CREATE TABLE orders (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_number     VARCHAR(30) NOT NULL UNIQUE,       -- ORD-2026-000123
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  payment_plan_id  UUID REFERENCES payment_plans(id) ON DELETE SET NULL,
  coupon_id        UUID REFERENCES coupons(id) ON DELETE SET NULL,
  status           order_status NOT NULL DEFAULT 'created',
  currency         CHAR(3) NOT NULL DEFAULT 'INR',
  subtotal         NUMERIC(12,2) NOT NULL CHECK (subtotal >= 0),
  discount_amount  NUMERIC(12,2) NOT NULL DEFAULT 0,
  tax_amount       NUMERIC(12,2) NOT NULL DEFAULT 0,
  total_amount     NUMERIC(12,2) NOT NULL CHECK (total_amount >= 0),
  amount_paid      NUMERIC(12,2) NOT NULL DEFAULT 0,
  amount_refunded  NUMERIC(12,2) NOT NULL DEFAULT 0,
  amount_due       NUMERIC(12,2) GENERATED ALWAYS AS (total_amount - amount_paid) STORED,
  billing_name     VARCHAR(200),
  billing_email    CITEXT,
  billing_phone    VARCHAR(20),
  billing_gstin    VARCHAR(20),                       -- for B2B invoices
  billing_address  JSONB,
  place_of_supply  VARCHAR(5),                        -- GST state code
  channel          VARCHAR(20) NOT NULL DEFAULT 'online',   -- online / counter / corporate
  counsellor_id    UUID REFERENCES users(id) ON DELETE SET NULL,  -- sales attribution
  created_by       UUID REFERENCES users(id),         -- staff who raised it for offline orders
  notes            TEXT,
  paid_at          TIMESTAMPTZ,
  cancelled_at     TIMESTAMPTZ,
  cancel_reason    TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (amount_paid >= 0 AND amount_paid <= total_amount)
);
CREATE INDEX ix_orders_user ON orders(user_id, created_at DESC);
CREATE INDEX ix_orders_status ON orders(status);

CREATE TABLE order_items (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id        UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  course_id       UUID REFERENCES courses(id) ON DELETE RESTRICT,
  batch_id        UUID REFERENCES batches(id) ON DELETE SET NULL,
  learning_path_id UUID REFERENCES learning_paths(id) ON DELETE RESTRICT,
  description     VARCHAR(255) NOT NULL,
  hsn_sac_code    VARCHAR(10),
  unit_price      NUMERIC(12,2) NOT NULL,
  quantity        SMALLINT NOT NULL DEFAULT 1 CHECK (quantity > 0),
  discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0,
  tax_rate        NUMERIC(5,2) NOT NULL DEFAULT 0,
  tax_amount      NUMERIC(12,2) NOT NULL DEFAULT 0,
  line_total      NUMERIC(12,2) NOT NULL,
  CHECK (course_id IS NOT NULL OR learning_path_id IS NOT NULL)
);
CREATE INDEX ix_order_items_order ON order_items(order_id);

CREATE TABLE coupon_redemptions (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  coupon_id       UUID NOT NULL REFERENCES coupons(id) ON DELETE RESTRICT,
  user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  order_id        UUID NOT NULL UNIQUE REFERENCES orders(id) ON DELETE CASCADE,
  discount_amount NUMERIC(12,2) NOT NULL,
  redeemed_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_coupon_redemptions_user ON coupon_redemptions(coupon_id, user_id);


-- =====================================================================================
-- 10. ENROLLMENT & PROGRESS
-- =====================================================================================
CREATE TABLE enrollments (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  enrollment_number VARCHAR(30) NOT NULL UNIQUE,
  user_id           UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  course_id         UUID NOT NULL REFERENCES courses(id) ON DELETE RESTRICT,
  batch_id          UUID REFERENCES batches(id) ON DELETE SET NULL,      -- NULL for self-paced
  order_id          UUID REFERENCES orders(id) ON DELETE SET NULL,
  learning_path_id  UUID REFERENCES learning_paths(id) ON DELETE SET NULL,
  source            enrollment_source NOT NULL DEFAULT 'purchase',
  status            enrollment_status NOT NULL DEFAULT 'pending_payment',
  hold_reason       VARCHAR(100),                  -- e.g. 'installment_overdue'
  access_starts_at  TIMESTAMPTZ,
  access_ends_at    TIMESTAMPTZ,
  progress_pct      NUMERIC(5,2) NOT NULL DEFAULT 0,
  attendance_pct    NUMERIC(5,2) NOT NULL DEFAULT 0,
  final_score       NUMERIC(6,2),
  final_grade       VARCHAR(5),
  last_accessed_at  TIMESTAMPTZ,
  completed_at      TIMESTAMPTZ,
  dropped_at        TIMESTAMPTZ,
  drop_reason       TEXT,
  enrolled_by       UUID REFERENCES users(id),     -- staff if admin-assigned
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (progress_pct BETWEEN 0 AND 100)
);
-- one live enrollment per learner per course
CREATE UNIQUE INDEX ux_enrollments_active ON enrollments(user_id, course_id)
  WHERE status IN ('pending_payment','active','on_hold');
CREATE INDEX ix_enrollments_batch ON enrollments(batch_id, status);
CREATE INDEX ix_enrollments_user ON enrollments(user_id);

CREATE TABLE batch_transfers (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  enrollment_id  UUID NOT NULL REFERENCES enrollments(id) ON DELETE CASCADE,
  from_batch_id  UUID REFERENCES batches(id),
  to_batch_id    UUID NOT NULL REFERENCES batches(id),
  reason         TEXT,
  transfer_fee   NUMERIC(10,2) NOT NULL DEFAULT 0,
  status         approval_status NOT NULL DEFAULT 'pending',
  requested_by   UUID REFERENCES users(id),
  approved_by    UUID REFERENCES users(id),
  approved_at    TIMESTAMPTZ,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE batch_waitlist (
  batch_id    UUID NOT NULL REFERENCES batches(id) ON DELETE CASCADE,
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  position    INT NOT NULL,
  notified_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (batch_id, user_id)
);

CREATE TABLE lesson_progress (
  enrollment_id         UUID NOT NULL REFERENCES enrollments(id) ON DELETE CASCADE,
  lesson_id             UUID NOT NULL REFERENCES lessons(id) ON DELETE CASCADE,
  status                progress_status NOT NULL DEFAULT 'not_started',
  progress_pct          NUMERIC(5,2) NOT NULL DEFAULT 0,
  last_position_seconds INT NOT NULL DEFAULT 0,      -- video resume point
  time_spent_seconds    INT NOT NULL DEFAULT 0,
  first_viewed_at       TIMESTAMPTZ,
  completed_at          TIMESTAMPTZ,
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (enrollment_id, lesson_id)
);

CREATE TABLE lesson_notes (                  -- learner's personal notes / bookmarks
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  lesson_id        UUID NOT NULL REFERENCES lessons(id) ON DELETE CASCADE,
  video_timestamp  INT,
  note             TEXT NOT NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- =====================================================================================
-- 07. ONLINE LABS — allocations, instances, usage (templates defined above)
-- =====================================================================================
CREATE TABLE course_lab_templates (           -- labs available across a course (beyond lesson-linked)
  course_id       UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  lab_template_id UUID NOT NULL REFERENCES lab_templates(id) ON DELETE CASCADE,
  quota_minutes   INT,                         -- default quota per learner
  PRIMARY KEY (course_id, lab_template_id)
);

CREATE TABLE lab_allocations (                -- per-learner lab quota
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  enrollment_id   UUID NOT NULL REFERENCES enrollments(id) ON DELETE CASCADE,
  lab_template_id UUID NOT NULL REFERENCES lab_templates(id) ON DELETE CASCADE,
  quota_minutes   INT NOT NULL,
  used_minutes    INT NOT NULL DEFAULT 0,
  valid_until     TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (enrollment_id, lab_template_id),
  CHECK (used_minutes >= 0)
);

CREATE TABLE lab_instances (                  -- a running/ran lab environment
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lab_template_id      UUID NOT NULL REFERENCES lab_templates(id) ON DELETE RESTRICT,
  user_id              UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  enrollment_id        UUID REFERENCES enrollments(id) ON DELETE SET NULL,
  lesson_id            UUID REFERENCES lessons(id) ON DELETE SET NULL,
  allocation_id        UUID REFERENCES lab_allocations(id) ON DELETE SET NULL,
  status               lab_instance_status NOT NULL DEFAULT 'requested',
  provider_instance_id VARCHAR(255),            -- container id / EC2 id / pod name
  region               VARCHAR(50),
  access_url           TEXT,
  access_token_hash    TEXT,
  credentials_enc      TEXT,
  started_at           TIMESTAMPTZ,
  last_activity_at     TIMESTAMPTZ,
  expires_at           TIMESTAMPTZ,
  stopped_at           TIMESTAMPTZ,
  billed_minutes       INT NOT NULL DEFAULT 0,
  validation_passed    BOOLEAN,
  validation_output    JSONB,
  error_message        TEXT,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_lab_instances_user ON lab_instances(user_id, created_at DESC);
CREATE INDEX ix_lab_instances_running ON lab_instances(status) WHERE status IN ('provisioning','running','paused');

CREATE TABLE lab_instance_events (
  id          BIGSERIAL PRIMARY KEY,
  instance_id UUID NOT NULL REFERENCES lab_instances(id) ON DELETE CASCADE,
  event_type  VARCHAR(40) NOT NULL,           -- start / stop / extend / idle_timeout / validate / error
  details     JSONB NOT NULL DEFAULT '{}',
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- =====================================================================================
-- 11. PAYMENTS & INSTALLMENTS
-- =====================================================================================
CREATE TABLE order_installments (             -- actual schedule for each order
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id         UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  seq_no           SMALLINT NOT NULL CHECK (seq_no >= 1),
  label            VARCHAR(100),
  amount           NUMERIC(12,2) NOT NULL CHECK (amount > 0),
  due_date         DATE NOT NULL,
  status           installment_status NOT NULL DEFAULT 'upcoming',
  amount_paid      NUMERIC(12,2) NOT NULL DEFAULT 0,
  late_fee_amount  NUMERIC(12,2) NOT NULL DEFAULT 0,
  waived_amount    NUMERIC(12,2) NOT NULL DEFAULT 0,
  waived_by        UUID REFERENCES users(id),
  waiver_reason    TEXT,
  paid_at          TIMESTAMPTZ,
  reminder_count   SMALLINT NOT NULL DEFAULT 0,
  last_reminder_at TIMESTAMPTZ,
  autopay_attempts SMALLINT NOT NULL DEFAULT 0,
  next_autopay_at  TIMESTAMPTZ,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (order_id, seq_no),
  CHECK (amount_paid >= 0 AND amount_paid <= amount + late_fee_amount)
);
CREATE INDEX ix_installments_due ON order_installments(due_date)
  WHERE status IN ('upcoming','due','partially_paid','overdue');

CREATE TABLE installment_reschedules (         -- audit when admin changes a due date / amount
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  installment_id  UUID NOT NULL REFERENCES order_installments(id) ON DELETE CASCADE,
  old_due_date    DATE NOT NULL,
  new_due_date    DATE NOT NULL,
  old_amount      NUMERIC(12,2),
  new_amount      NUMERIC(12,2),
  reason          TEXT,
  approved_by     UUID REFERENCES users(id),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE payment_mandates (               -- UPI AutoPay / e-NACH / card subscriptions for auto-debit
  id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id              UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  order_id             UUID NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  gateway              payment_gateway NOT NULL,
  method               payment_method NOT NULL,           -- upi_autopay / emandate / card
  gateway_customer_id  VARCHAR(255),
  gateway_mandate_id   VARCHAR(255) NOT NULL,             -- token / subscription id
  max_amount           NUMERIC(12,2) NOT NULL,
  frequency            interval_unit,
  status               mandate_status NOT NULL DEFAULT 'created',
  authorized_at        TIMESTAMPTZ,
  expires_at           TIMESTAMPTZ,
  cancelled_at         TIMESTAMPTZ,
  raw_response         JSONB,
  created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (gateway, gateway_mandate_id)
);

CREATE TABLE payments (                        -- every transaction attempt (online or offline)
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_number      VARCHAR(30) NOT NULL UNIQUE,         -- PAY-2026-000123
  order_id            UUID NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
  user_id             UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  mandate_id          UUID REFERENCES payment_mandates(id) ON DELETE SET NULL,
  gateway             payment_gateway NOT NULL,
  method              payment_method,
  currency            CHAR(3) NOT NULL DEFAULT 'INR',
  amount              NUMERIC(12,2) NOT NULL CHECK (amount > 0),
  gateway_fee         NUMERIC(10,2) NOT NULL DEFAULT 0,
  gateway_tax         NUMERIC(10,2) NOT NULL DEFAULT 0,
  status              payment_status NOT NULL DEFAULT 'initiated',
  gateway_order_id    VARCHAR(255),
  gateway_payment_id  VARCHAR(255),
  gateway_signature   TEXT,
  idempotency_key     VARCHAR(100) UNIQUE,
  instrument_details  JSONB,                -- masked card / UPI VPA / bank (never full PAN)
  failure_code        VARCHAR(100),
  failure_reason      TEXT,
  offline_reference   VARCHAR(100),         -- cheque no / UTR for bank transfer / receipt no
  recorded_by         UUID REFERENCES users(id),   -- staff, for offline payments
  verified_by         UUID REFERENCES users(id),
  raw_response        JSONB,
  initiated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  captured_at         TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX ux_payments_gateway_payment ON payments(gateway, gateway_payment_id)
  WHERE gateway_payment_id IS NOT NULL;
CREATE INDEX ix_payments_order ON payments(order_id);
CREATE INDEX ix_payments_status ON payments(status, created_at DESC);

CREATE TABLE payment_allocations (             -- one payment can settle one or many installments
  payment_id     UUID NOT NULL REFERENCES payments(id) ON DELETE CASCADE,
  installment_id UUID NOT NULL REFERENCES order_installments(id) ON DELETE RESTRICT,
  amount         NUMERIC(12,2) NOT NULL CHECK (amount > 0),
  late_fee_part  NUMERIC(12,2) NOT NULL DEFAULT 0,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (payment_id, installment_id)
);

CREATE TABLE refunds (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  refund_number     VARCHAR(30) NOT NULL UNIQUE,
  payment_id        UUID NOT NULL REFERENCES payments(id) ON DELETE RESTRICT,
  order_id          UUID NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
  amount            NUMERIC(12,2) NOT NULL CHECK (amount > 0),
  reason            TEXT NOT NULL,
  status            refund_status NOT NULL DEFAULT 'requested',
  gateway_refund_id VARCHAR(255),
  requested_by      UUID REFERENCES users(id),
  approved_by       UUID REFERENCES users(id),
  approved_at       TIMESTAMPTZ,
  processed_at      TIMESTAMPTZ,
  raw_response      JSONB,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE invoices (                        -- GST tax invoice / receipt per payment
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_number   VARCHAR(30) NOT NULL UNIQUE,      -- sequential per financial year
  financial_year   VARCHAR(9) NOT NULL,              -- 2026-27
  order_id         UUID NOT NULL REFERENCES orders(id) ON DELETE RESTRICT,
  payment_id       UUID REFERENCES payments(id) ON DELETE RESTRICT,
  refund_id        UUID REFERENCES refunds(id) ON DELETE RESTRICT,   -- for credit notes
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  location_id      UUID REFERENCES locations(id),    -- issuing GSTIN
  status           invoice_status NOT NULL DEFAULT 'issued',
  issue_date       DATE NOT NULL DEFAULT CURRENT_DATE,
  taxable_amount   NUMERIC(12,2) NOT NULL,
  cgst_amount      NUMERIC(12,2) NOT NULL DEFAULT 0,
  sgst_amount      NUMERIC(12,2) NOT NULL DEFAULT 0,
  igst_amount      NUMERIC(12,2) NOT NULL DEFAULT 0,
  total_amount     NUMERIC(12,2) NOT NULL,
  billing_snapshot JSONB NOT NULL,                   -- frozen name/address/GSTIN at issue time
  line_items       JSONB NOT NULL,
  pdf_asset_id     UUID REFERENCES media_assets(id),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_invoices_order ON invoices(order_id);

CREATE TABLE payment_webhook_events (           -- raw gateway callbacks, processed idempotently
  id               BIGSERIAL PRIMARY KEY,
  gateway          payment_gateway NOT NULL,
  event_id         VARCHAR(255) NOT NULL,
  event_type       VARCHAR(100) NOT NULL,          -- payment.captured / refund.processed ...
  payload          JSONB NOT NULL,
  signature_valid  BOOLEAN NOT NULL,
  processed_at     TIMESTAMPTZ,
  processing_error TEXT,
  retry_count      SMALLINT NOT NULL DEFAULT 0,
  received_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (gateway, event_id)
);

CREATE TABLE trainer_payouts (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trainer_id      UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE RESTRICT,
  batch_id        UUID REFERENCES batches(id) ON DELETE SET NULL,
  bank_account_id UUID REFERENCES trainer_bank_accounts(id),
  period_start    DATE NOT NULL,
  period_end      DATE NOT NULL,
  sessions_count  INT NOT NULL DEFAULT 0,
  hours_delivered NUMERIC(7,2) NOT NULL DEFAULT 0,
  gross_amount    NUMERIC(12,2) NOT NULL,
  tds_amount      NUMERIC(12,2) NOT NULL DEFAULT 0,
  deductions      NUMERIC(12,2) NOT NULL DEFAULT 0,
  net_amount      NUMERIC(12,2) NOT NULL,
  status          payout_status NOT NULL DEFAULT 'pending',
  approved_by     UUID REFERENCES users(id),
  paid_at         TIMESTAMPTZ,
  transaction_ref VARCHAR(100),
  remarks         TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (period_end >= period_start)
);


-- =====================================================================================
-- 12. ASSESSMENTS (quizzes, exams, coding tests) & ASSIGNMENTS
-- =====================================================================================
CREATE TABLE question_banks (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name        VARCHAR(200) NOT NULL,
  course_id   UUID REFERENCES courses(id) ON DELETE SET NULL,
  description TEXT,
  created_by  UUID REFERENCES users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE questions (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  bank_id         UUID REFERENCES question_banks(id) ON DELETE SET NULL,
  question_type   question_type NOT NULL,
  difficulty      difficulty_level NOT NULL DEFAULT 'medium',
  stem            TEXT NOT NULL,                 -- markdown, may include images
  explanation     TEXT,
  default_marks   NUMERIC(6,2) NOT NULL DEFAULT 1,
  negative_marks  NUMERIC(6,2) NOT NULL DEFAULT 0,
  skill_id        UUID REFERENCES skills(id) ON DELETE SET NULL,
  answer_key      JSONB,                         -- for fill_blank / matching / short answer
  coding_config   JSONB,                         -- languages, starter code, time/memory limits
  is_active       BOOLEAN NOT NULL DEFAULT TRUE,
  created_by      UUID REFERENCES users(id),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE question_options (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  question_id UUID NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
  option_text TEXT NOT NULL,
  is_correct  BOOLEAN NOT NULL DEFAULT FALSE,
  sort_order  INT NOT NULL DEFAULT 0
);

CREATE TABLE coding_test_cases (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  question_id     UUID NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
  input           TEXT NOT NULL,
  expected_output TEXT NOT NULL,
  is_hidden       BOOLEAN NOT NULL DEFAULT TRUE,
  weight          NUMERIC(5,2) NOT NULL DEFAULT 1
);

CREATE TABLE assessments (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title               VARCHAR(255) NOT NULL,
  assessment_type     assessment_type NOT NULL,
  course_id           UUID REFERENCES courses(id) ON DELETE CASCADE,
  lesson_id           UUID REFERENCES lessons(id) ON DELETE SET NULL,
  batch_id            UUID REFERENCES batches(id) ON DELETE CASCADE,   -- batch-specific exam
  instructions        TEXT,
  duration_minutes    INT,
  total_marks         NUMERIC(7,2) NOT NULL DEFAULT 0,
  pass_marks          NUMERIC(7,2) NOT NULL DEFAULT 0,
  weightage_pct       NUMERIC(5,2) NOT NULL DEFAULT 0,    -- contribution to final grade
  max_attempts        SMALLINT NOT NULL DEFAULT 1,
  shuffle_questions   BOOLEAN NOT NULL DEFAULT TRUE,
  shuffle_options     BOOLEAN NOT NULL DEFAULT TRUE,
  random_pick_count   INT,                                -- pick N random from linked questions
  show_results        VARCHAR(20) NOT NULL DEFAULT 'after_submit',  -- immediately / after_submit / after_close / never
  proctoring          JSONB NOT NULL DEFAULT '{}',        -- {"webcam":true,"tab_switch_limit":3}
  available_from      TIMESTAMPTZ,
  available_until     TIMESTAMPTZ,
  status              publish_status NOT NULL DEFAULT 'draft',
  created_by          UUID REFERENCES users(id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (pass_marks <= total_marks OR total_marks = 0)
);

CREATE TABLE assessment_questions (
  assessment_id UUID NOT NULL REFERENCES assessments(id) ON DELETE CASCADE,
  question_id   UUID NOT NULL REFERENCES questions(id) ON DELETE RESTRICT,
  marks         NUMERIC(6,2),
  sort_order    INT NOT NULL DEFAULT 0,
  section       VARCHAR(100),
  PRIMARY KEY (assessment_id, question_id)
);

CREATE TABLE assessment_attempts (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id     UUID NOT NULL REFERENCES assessments(id) ON DELETE CASCADE,
  user_id           UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  enrollment_id     UUID REFERENCES enrollments(id) ON DELETE SET NULL,
  attempt_no        SMALLINT NOT NULL,
  status            attempt_status NOT NULL DEFAULT 'in_progress',
  started_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  submitted_at      TIMESTAMPTZ,
  score             NUMERIC(7,2),
  percentage        NUMERIC(5,2),
  passed            BOOLEAN,
  graded_by         UUID REFERENCES users(id),
  graded_at         TIMESTAMPTZ,
  proctoring_flags  JSONB NOT NULL DEFAULT '[]',
  ip_address        INET,
  UNIQUE (assessment_id, user_id, attempt_no)
);

CREATE TABLE attempt_answers (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  attempt_id          UUID NOT NULL REFERENCES assessment_attempts(id) ON DELETE CASCADE,
  question_id         UUID NOT NULL REFERENCES questions(id) ON DELETE RESTRICT,
  selected_option_ids UUID[],
  answer_text         TEXT,
  code_submission     TEXT,
  code_language       VARCHAR(30),
  test_results        JSONB,
  is_correct          BOOLEAN,
  marks_awarded       NUMERIC(6,2),
  feedback            TEXT,
  time_spent_seconds  INT,
  answered_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (attempt_id, question_id)
);

CREATE TABLE assignments (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title            VARCHAR(255) NOT NULL,
  description      TEXT NOT NULL,
  course_id        UUID REFERENCES courses(id) ON DELETE CASCADE,
  lesson_id        UUID REFERENCES lessons(id) ON DELETE SET NULL,
  batch_id         UUID REFERENCES batches(id) ON DELETE CASCADE,
  attachment_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  max_marks        NUMERIC(6,2) NOT NULL DEFAULT 100,
  weightage_pct    NUMERIC(5,2) NOT NULL DEFAULT 0,
  rubric           JSONB,
  submission_types JSONB NOT NULL DEFAULT '["file","link","text"]',
  allow_late       BOOLEAN NOT NULL DEFAULT TRUE,
  late_penalty_pct NUMERIC(5,2) NOT NULL DEFAULT 0,
  available_from   TIMESTAMPTZ,
  due_at           TIMESTAMPTZ,
  status           publish_status NOT NULL DEFAULT 'draft',
  created_by       UUID REFERENCES users(id),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE assignment_submissions (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id   UUID NOT NULL REFERENCES assignments(id) ON DELETE CASCADE,
  user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  enrollment_id   UUID REFERENCES enrollments(id) ON DELETE SET NULL,
  version         SMALLINT NOT NULL DEFAULT 1,
  status          submission_status NOT NULL DEFAULT 'submitted',
  content_text    TEXT,
  submission_url  TEXT,
  asset_ids       UUID[],
  submitted_at    TIMESTAMPTZ,
  is_late         BOOLEAN NOT NULL DEFAULT FALSE,
  marks_awarded   NUMERIC(6,2),
  rubric_scores   JSONB,
  feedback        TEXT,
  graded_by       UUID REFERENCES users(id),
  graded_at       TIMESTAMPTZ,
  plagiarism_score NUMERIC(5,2),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (assignment_id, user_id, version)
);


-- =====================================================================================
-- 13. PROJECTS PLATFORM (capstone / mini / team projects)
-- =====================================================================================
CREATE TABLE projects (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title            VARCHAR(255) NOT NULL,
  slug             VARCHAR(275) NOT NULL UNIQUE,
  course_id        UUID REFERENCES courses(id) ON DELETE SET NULL,
  project_kind     VARCHAR(30) NOT NULL DEFAULT 'capstone',   -- mini / capstone / industry / hackathon
  difficulty       difficulty_level NOT NULL DEFAULT 'medium',
  summary          VARCHAR(500),
  brief_md         TEXT NOT NULL,                 -- problem statement
  tech_stack       JSONB NOT NULL DEFAULT '[]',
  dataset_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  starter_repo_url TEXT,
  lab_template_id  UUID REFERENCES lab_templates(id) ON DELETE SET NULL,
  rubric           JSONB,                          -- [{"criterion":"Code quality","max":20}]
  max_marks        NUMERIC(6,2) NOT NULL DEFAULT 100,
  is_team_project  BOOLEAN NOT NULL DEFAULT FALSE,
  min_team_size    SMALLINT NOT NULL DEFAULT 1,
  max_team_size    SMALLINT NOT NULL DEFAULT 1,
  estimated_hours  INT,
  industry_partner VARCHAR(200),
  status           publish_status NOT NULL DEFAULT 'draft',
  created_by       UUID REFERENCES users(id),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (max_team_size >= min_team_size)
);

CREATE TABLE project_milestones (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id     UUID NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  seq_no         SMALLINT NOT NULL,
  title          VARCHAR(255) NOT NULL,
  description    TEXT,
  deliverables   JSONB NOT NULL DEFAULT '[]',
  weightage_pct  NUMERIC(5,2) NOT NULL DEFAULT 0,
  due_offset_days INT,
  UNIQUE (project_id, seq_no)
);

CREATE TABLE batch_projects (                  -- project assigned to a batch with dates & mentor
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_id    UUID NOT NULL REFERENCES batches(id) ON DELETE CASCADE,
  project_id  UUID NOT NULL REFERENCES projects(id) ON DELETE RESTRICT,
  mentor_id   UUID REFERENCES trainer_profiles(user_id) ON DELETE SET NULL,
  starts_at   TIMESTAMPTZ,
  due_at      TIMESTAMPTZ,
  is_mandatory BOOLEAN NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (batch_id, project_id)
);

CREATE TABLE project_teams (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_project_id UUID NOT NULL REFERENCES batch_projects(id) ON DELETE CASCADE,
  name             VARCHAR(150) NOT NULL,
  mentor_id        UUID REFERENCES trainer_profiles(user_id) ON DELETE SET NULL,
  repo_url         TEXT,
  status           project_status NOT NULL DEFAULT 'not_started',
  final_score      NUMERIC(6,2),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (batch_project_id, name)
);

CREATE TABLE project_team_members (
  team_id   UUID NOT NULL REFERENCES project_teams(id) ON DELETE CASCADE,
  user_id   UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role      VARCHAR(50) NOT NULL DEFAULT 'member',   -- lead / member
  joined_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (team_id, user_id)
);

CREATE TABLE project_submissions (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  batch_project_id UUID NOT NULL REFERENCES batch_projects(id) ON DELETE CASCADE,
  milestone_id     UUID REFERENCES project_milestones(id) ON DELETE SET NULL,  -- NULL = final
  team_id          UUID REFERENCES project_teams(id) ON DELETE CASCADE,
  user_id          UUID REFERENCES users(id) ON DELETE CASCADE,                -- solo projects
  submitted_by     UUID NOT NULL REFERENCES users(id),
  version          SMALLINT NOT NULL DEFAULT 1,
  repo_url         TEXT,
  commit_sha       VARCHAR(64),
  demo_url         TEXT,
  video_asset_id   UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  report_asset_id  UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  notes            TEXT,
  status           submission_status NOT NULL DEFAULT 'submitted',
  submitted_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (team_id IS NOT NULL OR user_id IS NOT NULL)
);
CREATE INDEX ix_project_submissions_bp ON project_submissions(batch_project_id);

CREATE TABLE project_reviews (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id  UUID NOT NULL REFERENCES project_submissions(id) ON DELETE CASCADE,
  reviewer_id    UUID NOT NULL REFERENCES users(id),
  rubric_scores  JSONB,
  total_score    NUMERIC(6,2),
  decision       project_status NOT NULL,          -- approved / rejected / in_progress (changes requested)
  feedback       TEXT,
  reviewed_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE portfolio_items (                  -- showcase approved projects on learner profile
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  submission_id UUID REFERENCES project_submissions(id) ON DELETE SET NULL,
  title         VARCHAR(255) NOT NULL,
  description   TEXT,
  url           TEXT,
  is_public     BOOLEAN NOT NULL DEFAULT TRUE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- =====================================================================================
-- 14. CERTIFICATES
-- =====================================================================================
CREATE TABLE certificate_templates (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name                VARCHAR(150) NOT NULL,
  background_asset_id UUID REFERENCES media_assets(id),
  layout              JSONB NOT NULL,               -- field positions, fonts, signatures
  is_default          BOOLEAN NOT NULL DEFAULT FALSE,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE certificates (
  id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  certificate_number VARCHAR(40) NOT NULL UNIQUE,
  verification_code  VARCHAR(40) NOT NULL UNIQUE,  -- public verify URL / QR
  enrollment_id      UUID NOT NULL UNIQUE REFERENCES enrollments(id) ON DELETE RESTRICT,
  user_id            UUID NOT NULL REFERENCES users(id),
  course_id          UUID NOT NULL REFERENCES courses(id),
  batch_id           UUID REFERENCES batches(id),
  template_id        UUID REFERENCES certificate_templates(id),
  recipient_name     VARCHAR(200) NOT NULL,         -- frozen at issue time
  grade              VARCHAR(5),
  score              NUMERIC(6,2),
  issued_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at         TIMESTAMPTZ,
  pdf_asset_id       UUID REFERENCES media_assets(id),
  issued_by          UUID REFERENCES users(id),
  revoked_at         TIMESTAMPTZ,
  revoke_reason      TEXT
);
CREATE INDEX ix_certificates_user ON certificates(user_id);


-- =====================================================================================
-- 15. ENGAGEMENT — reviews, feedback, announcements, discussions
-- =====================================================================================
CREATE TABLE course_reviews (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id     UUID NOT NULL REFERENCES courses(id) ON DELETE CASCADE,
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  enrollment_id UUID REFERENCES enrollments(id) ON DELETE SET NULL,
  rating        SMALLINT NOT NULL CHECK (rating BETWEEN 1 AND 5),
  title         VARCHAR(200),
  body          TEXT,
  status        moderation_status NOT NULL DEFAULT 'pending',
  moderated_by  UUID REFERENCES users(id),
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (course_id, user_id)
);

CREATE TABLE trainer_feedback (                 -- per-session or end-of-batch trainer rating
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  trainer_id  UUID NOT NULL REFERENCES trainer_profiles(user_id) ON DELETE CASCADE,
  batch_id    UUID REFERENCES batches(id) ON DELETE CASCADE,
  session_id  UUID REFERENCES batch_sessions(id) ON DELETE CASCADE,
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rating      SMALLINT NOT NULL CHECK (rating BETWEEN 1 AND 5),
  ratings     JSONB,                       -- {"clarity":5,"pace":4,"doubt_solving":5}
  comments    TEXT,
  is_anonymous BOOLEAN NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX ux_trainer_feedback_session ON trainer_feedback(session_id, user_id) WHERE session_id IS NOT NULL;

CREATE TABLE announcements (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  scope        announcement_scope NOT NULL,
  course_id    UUID REFERENCES courses(id) ON DELETE CASCADE,
  batch_id     UUID REFERENCES batches(id) ON DELETE CASCADE,
  role_id      UUID REFERENCES roles(id) ON DELETE CASCADE,
  title        VARCHAR(255) NOT NULL,
  body         TEXT NOT NULL,
  is_pinned    BOOLEAN NOT NULL DEFAULT FALSE,
  publish_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at   TIMESTAMPTZ,
  channels     notification_channel[] NOT NULL DEFAULT '{in_app}',
  created_by   UUID NOT NULL REFERENCES users(id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (scope = 'global') OR
    (scope = 'course' AND course_id IS NOT NULL) OR
    (scope = 'batch'  AND batch_id  IS NOT NULL) OR
    (scope = 'role'   AND role_id   IS NOT NULL)
  )
);

CREATE TABLE discussion_threads (               -- Q&A / doubt forum
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id    UUID REFERENCES courses(id) ON DELETE CASCADE,
  batch_id     UUID REFERENCES batches(id) ON DELETE CASCADE,
  lesson_id    UUID REFERENCES lessons(id) ON DELETE SET NULL,
  author_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title        VARCHAR(255) NOT NULL,
  body         TEXT NOT NULL,
  is_question  BOOLEAN NOT NULL DEFAULT TRUE,
  is_resolved  BOOLEAN NOT NULL DEFAULT FALSE,
  is_pinned    BOOLEAN NOT NULL DEFAULT FALSE,
  is_locked    BOOLEAN NOT NULL DEFAULT FALSE,
  reply_count  INT NOT NULL DEFAULT 0,
  upvotes      INT NOT NULL DEFAULT 0,
  last_activity_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at   TIMESTAMPTZ
);
CREATE INDEX ix_threads_course ON discussion_threads(course_id, last_activity_at DESC);
CREATE INDEX ix_threads_batch ON discussion_threads(batch_id, last_activity_at DESC);

CREATE TABLE discussion_posts (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  thread_id        UUID NOT NULL REFERENCES discussion_threads(id) ON DELETE CASCADE,
  parent_post_id   UUID REFERENCES discussion_posts(id) ON DELETE CASCADE,
  author_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  body             TEXT NOT NULL,
  is_accepted_answer BOOLEAN NOT NULL DEFAULT FALSE,
  upvotes          INT NOT NULL DEFAULT 0,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at       TIMESTAMPTZ
);

CREATE TABLE discussion_votes (
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  thread_id  UUID REFERENCES discussion_threads(id) ON DELETE CASCADE,
  post_id    UUID REFERENCES discussion_posts(id) ON DELETE CASCADE,
  value      SMALLINT NOT NULL CHECK (value IN (-1, 1)),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK ((thread_id IS NULL) <> (post_id IS NULL))
);
CREATE UNIQUE INDEX ux_votes_thread ON discussion_votes(user_id, thread_id) WHERE thread_id IS NOT NULL;
CREATE UNIQUE INDEX ux_votes_post   ON discussion_votes(user_id, post_id)   WHERE post_id IS NOT NULL;


-- =====================================================================================
-- 16. NOTIFICATIONS & SUPPORT
-- =====================================================================================
CREATE TABLE notification_templates (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code        VARCHAR(100) NOT NULL,          -- installment_due_reminder, session_starting ...
  channel     notification_channel NOT NULL,
  locale      VARCHAR(10) NOT NULL DEFAULT 'en-IN',
  subject     VARCHAR(255),
  body        TEXT NOT NULL,                  -- with {{placeholders}}
  provider_template_id VARCHAR(150),          -- DLT / WhatsApp approved template id
  is_active   BOOLEAN NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (code, channel, locale)
);

CREATE TABLE notifications (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  template_id   UUID REFERENCES notification_templates(id) ON DELETE SET NULL,
  channel       notification_channel NOT NULL,
  title         VARCHAR(255),
  body          TEXT NOT NULL,
  action_url    TEXT,
  entity_type   VARCHAR(50),                  -- order / installment / session / assignment
  entity_id     UUID,
  status        notification_status NOT NULL DEFAULT 'queued',
  provider_message_id VARCHAR(255),
  error         TEXT,
  scheduled_for TIMESTAMPTZ NOT NULL DEFAULT now(),
  sent_at       TIMESTAMPTZ,
  read_at       TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_notifications_user_unread ON notifications(user_id, created_at DESC) WHERE read_at IS NULL;
CREATE INDEX ix_notifications_queue ON notifications(scheduled_for) WHERE status = 'queued';

CREATE TABLE notification_preferences (
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category   VARCHAR(50) NOT NULL,             -- payments / classes / marketing / assessments
  channel    notification_channel NOT NULL,
  enabled    BOOLEAN NOT NULL DEFAULT TRUE,
  PRIMARY KEY (user_id, category, channel)
);

CREATE TABLE support_tickets (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_number  VARCHAR(30) NOT NULL UNIQUE,
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category       ticket_category NOT NULL,
  priority       ticket_priority NOT NULL DEFAULT 'medium',
  status         ticket_status NOT NULL DEFAULT 'open',
  subject        VARCHAR(255) NOT NULL,
  description    TEXT NOT NULL,
  course_id      UUID REFERENCES courses(id) ON DELETE SET NULL,
  batch_id       UUID REFERENCES batches(id) ON DELETE SET NULL,
  order_id       UUID REFERENCES orders(id) ON DELETE SET NULL,
  assigned_to    UUID REFERENCES users(id) ON DELETE SET NULL,
  sla_due_at     TIMESTAMPTZ,
  first_response_at TIMESTAMPTZ,
  resolved_at    TIMESTAMPTZ,
  satisfaction_rating SMALLINT CHECK (satisfaction_rating BETWEEN 1 AND 5),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_tickets_status ON support_tickets(status, priority);
CREATE INDEX ix_tickets_assignee ON support_tickets(assigned_to) WHERE status NOT IN ('resolved','closed');

CREATE TABLE ticket_messages (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_id    UUID NOT NULL REFERENCES support_tickets(id) ON DELETE CASCADE,
  author_id    UUID NOT NULL REFERENCES users(id),
  body         TEXT NOT NULL,
  asset_ids    UUID[],
  is_internal  BOOLEAN NOT NULL DEFAULT FALSE,   -- staff-only note
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);


-- =====================================================================================
-- 17. CRM / LEADS — for Nithub admissions & sales team
-- =====================================================================================
CREATE TABLE leads (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  full_name        VARCHAR(200) NOT NULL,
  email            CITEXT,
  phone            VARCHAR(20),
  city             VARCHAR(100),
  interested_course_id UUID REFERENCES courses(id) ON DELETE SET NULL,
  preferred_mode   batch_mode,
  source           lead_source NOT NULL DEFAULT 'website',
  utm              JSONB NOT NULL DEFAULT '{}',    -- utm_source / medium / campaign
  status           lead_status NOT NULL DEFAULT 'new',
  score            SMALLINT,
  assigned_to      UUID REFERENCES users(id) ON DELETE SET NULL,
  location_id      UUID REFERENCES locations(id) ON DELETE SET NULL,
  next_follow_up_at TIMESTAMPTZ,
  converted_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
  converted_order_id UUID REFERENCES orders(id) ON DELETE SET NULL,
  lost_reason      TEXT,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_leads_assignee_status ON leads(assigned_to, status);
CREATE INDEX ix_leads_followup ON leads(next_follow_up_at) WHERE status NOT IN ('converted','lost','not_interested');

CREATE TABLE lead_activities (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  lead_id       UUID NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
  activity_type VARCHAR(30) NOT NULL,            -- call / email / whatsapp / meeting / demo_class / note
  outcome       VARCHAR(100),
  notes         TEXT,
  performed_by  UUID REFERENCES users(id),
  performed_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE demo_class_registrations (         -- free demo / webinar sign-ups
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id  UUID REFERENCES batch_sessions(id) ON DELETE CASCADE,
  lead_id     UUID REFERENCES leads(id) ON DELETE CASCADE,
  user_id     UUID REFERENCES users(id) ON DELETE CASCADE,
  attended    BOOLEAN,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (lead_id IS NOT NULL OR user_id IS NOT NULL)
);


-- =====================================================================================
-- 18. PLACEMENTS
-- =====================================================================================
CREATE TABLE companies (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name          VARCHAR(200) NOT NULL UNIQUE,
  website       TEXT,
  industry      VARCHAR(100),
  logo_asset_id UUID REFERENCES media_assets(id) ON DELETE SET NULL,
  contact_name  VARCHAR(150),
  contact_email CITEXT,
  contact_phone VARCHAR(20),
  is_active     BOOLEAN NOT NULL DEFAULT TRUE,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE job_postings (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id       UUID NOT NULL REFERENCES companies(id) ON DELETE CASCADE,
  title            VARCHAR(200) NOT NULL,
  description      TEXT,
  location         VARCHAR(150),
  work_mode        VARCHAR(20),                -- onsite / remote / hybrid
  employment_type  VARCHAR(30),                -- full_time / internship / contract
  min_ctc          NUMERIC(12,2),
  max_ctc          NUMERIC(12,2),
  eligibility      JSONB NOT NULL DEFAULT '{}',  -- {"courses":[...],"min_score":70,"grad_years":[2025,2026]}
  status           job_status NOT NULL DEFAULT 'draft',
  apply_by         DATE,
  posted_by        UUID REFERENCES users(id),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE job_posting_skills (
  job_id   UUID NOT NULL REFERENCES job_postings(id) ON DELETE CASCADE,
  skill_id UUID NOT NULL REFERENCES skills(id) ON DELETE CASCADE,
  PRIMARY KEY (job_id, skill_id)
);

CREATE TABLE job_applications (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id           UUID NOT NULL REFERENCES job_postings(id) ON DELETE CASCADE,
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  resume_asset_id  UUID REFERENCES media_assets(id),
  status           application_status NOT NULL DEFAULT 'applied',
  interview_at     TIMESTAMPTZ,
  offered_ctc      NUMERIC(12,2),
  remarks          TEXT,
  updated_by       UUID REFERENCES users(id),
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (job_id, user_id)
);


-- =====================================================================================
-- 19. ADMINISTRATION
-- =====================================================================================
CREATE TABLE audit_logs (                       -- who changed what (admin actions, finance, grades)
  id          BIGSERIAL PRIMARY KEY,
  actor_id    UUID REFERENCES users(id) ON DELETE SET NULL,
  action      VARCHAR(100) NOT NULL,            -- e.g. order.refund.approve
  entity_type VARCHAR(60) NOT NULL,
  entity_id   UUID,
  old_values  JSONB,
  new_values  JSONB,
  ip_address  INET,
  user_agent  TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_audit_entity ON audit_logs(entity_type, entity_id);
CREATE INDEX ix_audit_actor ON audit_logs(actor_id, created_at DESC);

CREATE TABLE system_settings (
  key         VARCHAR(100) PRIMARY KEY,         -- e.g. payments.default_gateway
  value       JSONB NOT NULL,
  description TEXT,
  is_secret   BOOLEAN NOT NULL DEFAULT FALSE,
  updated_by  UUID REFERENCES users(id),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE holidays (                          -- used when generating batch session calendars
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  holiday_date DATE NOT NULL,
  name        VARCHAR(150) NOT NULL,
  location_id UUID REFERENCES locations(id) ON DELETE CASCADE,   -- NULL = all centres
  UNIQUE (holiday_date, location_id)
);


-- =====================================================================================
-- 20. TRIGGERS, VIEWS, FUNCTIONS, SEED DATA
-- =====================================================================================

-- Attach updated_at trigger to every lms table that has an updated_at column
DO $$
DECLARE r RECORD;
BEGIN
  FOR r IN
    SELECT table_name FROM information_schema.columns
    WHERE table_schema = 'lms' AND column_name = 'updated_at'
      AND table_name IN (SELECT table_name FROM information_schema.tables
                         WHERE table_schema = 'lms' AND table_type = 'BASE TABLE')
  LOOP
    EXECUTE format(
      'CREATE TRIGGER trg_%1$s_updated_at BEFORE UPDATE ON lms.%1$I
       FOR EACH ROW EXECUTE FUNCTION lms.set_updated_at()', r.table_name);
  END LOOP;
END $$;

-- Keep batch enrolled_count in sync with active enrollments
CREATE OR REPLACE FUNCTION lms.sync_batch_enrolled_count() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE b UUID;
BEGIN
  FOR b IN SELECT DISTINCT x FROM unnest(ARRAY[
      CASE WHEN TG_OP <> 'INSERT' THEN OLD.batch_id END,
      CASE WHEN TG_OP <> 'DELETE' THEN NEW.batch_id END]) AS x WHERE x IS NOT NULL
  LOOP
    UPDATE lms.batches SET enrolled_count = (
      SELECT count(*) FROM lms.enrollments e
      WHERE e.batch_id = b AND e.status IN ('active','on_hold','completed','pending_payment'))
    WHERE id = b;
  END LOOP;
  RETURN NULL;
END $$;

CREATE TRIGGER trg_enrollments_batch_count
AFTER INSERT OR UPDATE OF batch_id, status OR DELETE ON enrollments
FOR EACH ROW EXECUTE FUNCTION lms.sync_batch_enrolled_count();

-- Recalculate installment + order totals after a captured payment is allocated
CREATE OR REPLACE FUNCTION lms.apply_payment_allocation() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_order UUID;
BEGIN
  UPDATE lms.order_installments i
     SET amount_paid = s.paid,
         status = CASE WHEN s.paid >= i.amount + i.late_fee_amount - i.waived_amount THEN 'paid'::lms.installment_status
                       WHEN s.paid > 0 THEN 'partially_paid'::lms.installment_status
                       ELSE i.status END,
         paid_at = CASE WHEN s.paid >= i.amount + i.late_fee_amount - i.waived_amount THEN now() ELSE i.paid_at END
    FROM (SELECT pa.installment_id, sum(pa.amount) AS paid
            FROM lms.payment_allocations pa
            JOIN lms.payments p ON p.id = pa.payment_id AND p.status = 'captured'
           WHERE pa.installment_id = NEW.installment_id
           GROUP BY pa.installment_id) s
   WHERE i.id = s.installment_id
  RETURNING i.order_id INTO v_order;

  IF v_order IS NOT NULL THEN
    UPDATE lms.orders o
       SET amount_paid = LEAST(o.total_amount, (
             SELECT coalesce(sum(LEAST(amount_paid, amount)),0) FROM lms.order_installments WHERE order_id = o.id)),
           status = CASE
             WHEN NOT EXISTS (SELECT 1 FROM lms.order_installments
                              WHERE order_id = o.id AND status NOT IN ('paid','waived','cancelled'))
               THEN 'paid'::lms.order_status
             ELSE 'partially_paid'::lms.order_status END,
           paid_at = CASE
             WHEN NOT EXISTS (SELECT 1 FROM lms.order_installments
                              WHERE order_id = o.id AND status NOT IN ('paid','waived','cancelled'))
               THEN now() ELSE o.paid_at END
     WHERE o.id = v_order;
  END IF;
  RETURN NULL;
END $$;

CREATE TRIGGER trg_payment_allocations_apply
AFTER INSERT ON payment_allocations
FOR EACH ROW EXECUTE FUNCTION lms.apply_payment_allocation();

-- Nightly job: mark overdue installments, add late fees, put enrollments on hold
CREATE OR REPLACE FUNCTION lms.process_overdue_installments(p_today DATE DEFAULT CURRENT_DATE)
RETURNS INT LANGUAGE plpgsql AS $$
DECLARE n INT;
BEGIN
  -- due today
  UPDATE lms.order_installments SET status = 'due'
   WHERE status = 'upcoming' AND due_date <= p_today;

  -- past grace period -> overdue + late fee (once)
  UPDATE lms.order_installments i
     SET status = 'overdue',
         late_fee_amount = CASE
            WHEN i.late_fee_amount > 0 OR pp.late_fee_type IS NULL THEN i.late_fee_amount
            WHEN pp.late_fee_type = 'flat' THEN pp.late_fee_value
            ELSE round(i.amount * pp.late_fee_value / 100, 2) END
    FROM lms.orders o
    LEFT JOIN lms.payment_plans pp ON pp.id = o.payment_plan_id
   WHERE o.id = i.order_id
     AND i.status IN ('due','partially_paid')
     AND i.due_date + coalesce(pp.grace_period_days,0) < p_today;
  GET DIAGNOSTICS n = ROW_COUNT;

  -- overdue beyond suspension threshold -> enrollment on hold
  UPDATE lms.enrollments e
     SET status = 'on_hold', hold_reason = 'installment_overdue'
    FROM lms.order_installments i
    JOIN lms.orders o ON o.id = i.order_id
    LEFT JOIN lms.payment_plans pp ON pp.id = o.payment_plan_id
   WHERE e.order_id = o.id
     AND e.status = 'active'
     AND i.status = 'overdue'
     AND i.due_date + coalesce(pp.suspend_access_after_days, 7) < p_today;

  RETURN n;
END $$;

-- Views for admin / finance dashboards
CREATE OR REPLACE VIEW v_outstanding_installments AS
SELECT i.id AS installment_id, o.order_number, u.id AS user_id,
       u.first_name || coalesce(' ' || u.last_name, '') AS candidate_name,
       u.email, u.phone, i.seq_no, i.due_date, i.status,
       (i.amount + i.late_fee_amount - i.waived_amount - i.amount_paid) AS balance,
       GREATEST(CURRENT_DATE - i.due_date, 0) AS days_overdue
  FROM order_installments i
  JOIN orders o ON o.id = i.order_id
  JOIN users  u ON u.id = o.user_id
 WHERE i.status IN ('due','partially_paid','overdue');

CREATE OR REPLACE VIEW v_batch_overview AS
SELECT b.id AS batch_id, b.code, b.name, c.title AS course_title, b.mode, b.status,
       b.start_date, b.end_date, b.capacity, b.enrolled_count,
       (b.capacity - b.enrolled_count) AS seats_left,
       (SELECT string_agg(u.first_name || coalesce(' ' || u.last_name,''), ', ')
          FROM batch_trainers bt JOIN users u ON u.id = bt.trainer_id
         WHERE bt.batch_id = b.id AND bt.removed_at IS NULL) AS trainers,
       (SELECT count(*) FROM batch_sessions s WHERE s.batch_id = b.id AND s.status = 'completed') AS sessions_done,
       (SELECT count(*) FROM batch_sessions s WHERE s.batch_id = b.id) AS sessions_total
  FROM batches b
  JOIN courses c ON c.id = b.course_id
 WHERE b.deleted_at IS NULL;

CREATE OR REPLACE VIEW v_trainer_schedule AS
SELECT s.trainer_id, s.id AS session_id, b.code AS batch_code, c.title AS course_title,
       s.title, s.starts_at, s.ends_at, s.meeting_provider, s.meeting_url, s.status
  FROM batch_sessions s
  JOIN batches b ON b.id = s.batch_id
  JOIN courses c ON c.id = b.course_id;

CREATE OR REPLACE VIEW v_revenue_daily AS
SELECT date_trunc('day', p.captured_at)::date AS day, p.gateway, p.method,
       count(*) AS payments, sum(p.amount) AS gross, sum(p.gateway_fee + p.gateway_tax) AS fees
  FROM payments p
 WHERE p.status = 'captured'
 GROUP BY 1, 2, 3;

-- ---------- Seed: roles ----------
INSERT INTO roles (code, name, description, is_system) VALUES
 ('super_admin',      'Super Admin',       'Full platform control',                          TRUE),
 ('admin',            'Admin',             'Nithub operations admin',                        TRUE),
 ('academic_manager', 'Academic Manager',  'Courses, batches, trainer allocation',           TRUE),
 ('content_manager',  'Content Manager',   'Catalogue, materials, question banks',           TRUE),
 ('counsellor',       'Admission Counsellor','Leads, enrolments, offline orders',            TRUE),
 ('finance',          'Finance',           'Payments, refunds, invoices, payouts',           TRUE),
 ('support_agent',    'Support Agent',     'Support tickets',                                TRUE),
 ('placement_officer','Placement Officer', 'Companies, jobs, applications',                  TRUE),
 ('trainer',          'Trainer',           'Teaches batches, grades work',                   TRUE),
 ('mentor',           'Mentor',            'Reviews projects, answers doubts',               TRUE),
 ('candidate',        'Candidate',         'Learner',                                        TRUE);

-- ---------- Seed: permissions ----------
INSERT INTO permissions (code, module) VALUES
 ('user.view','users'),('user.manage','users'),('role.manage','users'),
 ('trainer.approve','users'),
 ('course.view','catalog'),('course.create','catalog'),('course.edit','catalog'),('course.publish','catalog'),
 ('catalog.manage','catalog'),
 ('batch.view','batches'),('batch.manage','batches'),('batch.assign_trainer','batches'),
 ('session.manage','batches'),('attendance.mark','batches'),('material.upload','batches'),
 ('enrollment.view','enrollment'),('enrollment.manage','enrollment'),('enrollment.transfer','enrollment'),
 ('lab.use','labs'),('lab.manage','labs'),
 ('assessment.manage','assessments'),('assessment.grade','assessments'),
 ('project.manage','projects'),('project.review','projects'),
 ('certificate.issue','certificates'),('certificate.revoke','certificates'),
 ('order.view','payments'),('order.create_offline','payments'),
 ('payment.record_offline','payments'),('payment.view','payments'),
 ('installment.reschedule','payments'),('installment.waive','payments'),
 ('refund.request','payments'),('refund.approve','payments'),
 ('coupon.manage','payments'),('payout.manage','payments'),('invoice.view','payments'),
 ('lead.view','crm'),('lead.manage','crm'),
 ('ticket.view','support'),('ticket.manage','support'),
 ('announcement.create','engagement'),('review.moderate','engagement'),
 ('placement.manage','placements'),
 ('report.view','reports'),('settings.manage','admin'),('audit.view','admin');

-- super_admin & admin: everything (admin minus role/settings management)
INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r CROSS JOIN permissions p WHERE r.code = 'super_admin';

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r CROSS JOIN permissions p
 WHERE r.code = 'admin' AND p.code NOT IN ('role.manage','settings.manage');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.id, p.id FROM roles r JOIN permissions p ON p.code = ANY (CASE r.code
   WHEN 'academic_manager' THEN ARRAY['course.view','course.edit','batch.view','batch.manage','batch.assign_trainer',
        'session.manage','attendance.mark','enrollment.view','enrollment.manage','enrollment.transfer','trainer.approve',
        'assessment.manage','project.manage','certificate.issue','announcement.create','report.view','lab.manage']
   WHEN 'content_manager'  THEN ARRAY['course.view','course.create','course.edit','catalog.manage','material.upload',
        'assessment.manage','project.manage','lab.manage']
   WHEN 'counsellor'       THEN ARRAY['course.view','batch.view','lead.view','lead.manage','enrollment.view',
        'enrollment.manage','order.view','order.create_offline','payment.record_offline','refund.request']
   WHEN 'finance'          THEN ARRAY['order.view','payment.view','payment.record_offline','installment.reschedule',
        'installment.waive','refund.approve','coupon.manage','payout.manage','invoice.view','report.view']
   WHEN 'support_agent'    THEN ARRAY['ticket.view','ticket.manage','user.view','enrollment.view','order.view']
   WHEN 'placement_officer' THEN ARRAY['placement.manage','user.view','report.view']
   WHEN 'trainer'          THEN ARRAY['course.view','batch.view','session.manage','attendance.mark','material.upload',
        'assessment.manage','assessment.grade','project.review','announcement.create','lab.use']
   WHEN 'mentor'           THEN ARRAY['batch.view','project.review','assessment.grade']
   WHEN 'candidate'        THEN ARRAY['course.view','lab.use','refund.request']
 END);

-- ---------- Seed: settings ----------
INSERT INTO system_settings (key, value, description) VALUES
 ('payments.default_gateway',      '"razorpay"',  'Primary online payment gateway'),
 ('payments.currency',             '"INR"',       'Default currency'),
 ('payments.reminder_days_before', '[7,3,1]',     'Installment reminder schedule (days before due)'),
 ('auth.otp_ttl_seconds',          '300',         'OTP validity'),
 ('auth.max_failed_logins',        '5',           'Lock account after N failures'),
 ('auth.lockout_minutes',          '15',          'Account lock duration'),
 ('labs.max_concurrent_per_user',  '1',           'Running lab instances allowed per learner'),
 ('certificates.prefix',           '"NIT-CERT"',  'Certificate number prefix');

COMMIT;
