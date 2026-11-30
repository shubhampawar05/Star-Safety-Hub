-- =====================================================================
-- Star Safety Hub — Lead to Payment System
-- Database schema v1.3 (PostgreSQL 16) — packing and dispatch split, 30 Nov 2026
-- Source of truth for requirements: PRD v2 (Claude doc), 30 Nov 2026.
-- Requirement IDs (FR-xx, BR-xx, NFR-xx) are noted next to the tables
-- that implement them.
--
-- Conventions
--   * bigint identity primary keys named id.
--   * Every business table has created_at/created_by/updated_at/updated_by
--     and a version column for optimistic locking (FR-SYS-04).
--   * Soft delete only: deleted_at/deleted_by (FR-ACC-03, BR-12).
--   * Fixed statuses are text + CHECK. Lists the client edits
--     (stages, reasons, units, spec fields) are tables (NFR-15).
--   * Garment specs are jsonb because Admin can add spec fields per
--     style (FR-SPEC-01). Quantities that are added up or checked
--     (order sizes, allocations, cartons) are normal rows.
--   * Money numeric(14,2), quantities numeric(12,2) (gloves come in
--     pairs, fabric in metres), rupees only.
--   * The "ONE" size code is used for items without sizes (FR-SPEC-05).
-- =====================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pg_trgm;   -- fuzzy search, duplicate checks (FR-SYS-01, FR-CUS-05)
CREATE EXTENSION IF NOT EXISTS citext;    -- case-insensitive logins and numbers

CREATE SCHEMA IF NOT EXISTS ssh;
SET search_path = ssh, public;

-- ---------------------------------------------------------------------
-- 0. Helpers
-- ---------------------------------------------------------------------

-- Keeps updated_at and version current on every update.
-- Background jobs (status refresh, Busy sync) run with SET LOCAL app.system = 'on'
-- so they do not bump version and raise false "someone changed this" warnings.
-- Saving child rows (sizes, allocations, cartons) must also bump the parent:
--   UPDATE orders SET version = version WHERE id = $1 AND version = $2;  -- 0 rows = conflict
CREATE FUNCTION touch_row() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  IF coalesce(current_setting('app.system', true), '') <> 'on' THEN
    NEW.version := OLD.version + 1;
  END IF;
  RETURN NEW;
END $$;

-- =====================================================================
-- 1. Users, company, settings, number series, lists
-- =====================================================================

-- FR-ACC-01, FR-MST-07. Roles are flags: a user can be Sales and Operations.
CREATE TABLE users (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  full_name        text        NOT NULL,
  login            citext      NOT NULL UNIQUE,
  mobile           text,
  email            citext,
  password_hash    text        NOT NULL,             -- argon2/bcrypt (NFR-06)
  is_admin         boolean     NOT NULL DEFAULT false,
  is_sales         boolean     NOT NULL DEFAULT false,
  is_operations    boolean     NOT NULL DEFAULT false,
  is_active        boolean     NOT NULL DEFAULT true, -- deactivate, never delete
  must_change_password boolean NOT NULL DEFAULT false, -- set when Admin resets a password (R-01)
  failed_logins    int         NOT NULL DEFAULT 0,
  locked_until     timestamptz,                       -- 5 wrong tries -> 15 min (NFR-06)
  last_login_at    timestamptz,
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  version          int         NOT NULL DEFAULT 1,
  CONSTRAINT users_has_role CHECK (is_admin OR is_sales OR is_operations)
);

-- Server-side sessions (60 min idle timeout, NFR-06).
CREATE TABLE user_sessions (
  id             uuid        PRIMARY KEY,
  user_id        bigint      NOT NULL REFERENCES users(id),
  created_at     timestamptz NOT NULL DEFAULT now(),
  last_seen_at   timestamptz NOT NULL DEFAULT now(),
  ended_at       timestamptz,
  ip_address     inet
);
CREATE INDEX ix_user_sessions_user ON user_sessions(user_id) WHERE ended_at IS NULL;

-- Uploaded files. Every document, picture, PO PDF, recording, GR copy (FR-DOC-02).
CREATE TABLE files (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  storage_path    text        NOT NULL UNIQUE,     -- path on the server disk
  original_name   text        NOT NULL,
  mime_type       text        NOT NULL,
  size_bytes      bigint      NOT NULL CHECK (size_bytes > 0 AND size_bytes <= 314572800), -- 300 MB
  sha256          char(64)    NOT NULL,            -- duplicate-upload warning
  uploaded_by     bigint      NOT NULL REFERENCES users(id),
  uploaded_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ix_files_sha ON files(sha256);

-- FR-MST-06. One row. Two taglines and two websites (FR-MST-06, Q-21).
CREATE TABLE company_profile (
  id                   smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  legal_name           text NOT NULL,                 -- STAR SAFETY HUB
  brand_name           text,                          -- INLIGHT
  address_line1        text NOT NULL,
  address_line2        text,
  city                 text NOT NULL,
  state                text NOT NULL,
  pin                  char(6) NOT NULL CHECK (pin ~ '^[0-9]{6}$'),
  telephone            text,
  mobiles              text,
  email_primary        text,
  email_secondary      text,
  website_primary      text,                          -- inlightsafety.com
  website_secondary    text,                          -- reflectivesafetyjackets.in
  tagline_primary      text,                          -- ISI tagline (invoice style)
  tagline_secondary    text,                          -- parcel-label tagline
  gstin                char(15),
  pan                  char(10),
  msme_no              text,
  signatory_name       text,                          -- Naveen Gupta
  signatory_title      text,                          -- Partner
  logo_file_id         bigint REFERENCES files(id),
  marks_file_id        bigint REFERENCES files(id),   -- ISO / ISI / Make in India strip
  default_quote_terms  jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(default_quote_terms) = 'array'),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  updated_by           bigint REFERENCES users(id),
  version              int NOT NULL DEFAULT 1
);

-- FR-MST-08. Typed values; the app validates per key.
CREATE TABLE settings (
  key          text PRIMARY KEY,
  value        jsonb NOT NULL,
  description  text NOT NULL,
  updated_at   timestamptz NOT NULL DEFAULT now(),
  updated_by   bigint REFERENCES users(id)
);

-- FR-MST-05, BR-06. Numbers continue the client's series (decided 30 Nov).
CREATE TABLE number_series (
  code          text PRIMARY KEY,         -- sample_sheet, tds, quotation, job, order, lead
  label         text NOT NULL,
  prefix        text NOT NULL DEFAULT '', -- 'A-' for TDS
  next_number   int  NOT NULL CHECK (next_number > 0),
  pad_width     int  NOT NULL DEFAULT 0 CHECK (pad_width BETWEEN 0 AND 10),
  last_issued   int,                      -- highest number handed out by the system
  updated_at    timestamptz NOT NULL DEFAULT now(),
  updated_by    bigint REFERENCES users(id),
  CONSTRAINT next_after_issued CHECK (last_issued IS NULL OR next_number > last_issued)  -- FR-MST-05
);

-- Returns the next formatted number and advances the series atomically.
CREATE FUNCTION next_doc_number(p_code text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  r number_series%ROWTYPE;
  n text;
BEGIN
  -- Row lock is held to commit: do not render PDFs in the same transaction.
  UPDATE number_series SET last_issued = next_number, next_number = next_number + 1, updated_at = now()
   WHERE code = p_code
  RETURNING * INTO r;
  IF NOT FOUND THEN RAISE EXCEPTION 'Unknown number series %', p_code; END IF;
  n := (r.next_number - 1)::text;
  IF r.pad_width > length(n) THEN n := lpad(n, r.pad_width, '0'); END IF;  -- 228 -> 0228
  RETURN r.prefix || n;
END $$;

-- Lists the client edits (FR-MST-04): lost reasons, hold reasons, document
-- types, lead sources, industries, contact departments, deduction types.
CREATE TABLE list_values (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  list_code   text NOT NULL CHECK (list_code IN
                ('lost_reason','hold_reason','document_type','lead_source',
                 'industry','department','cancel_reason')),
  value       text NOT NULL,
  sort_order  int  NOT NULL DEFAULT 0,
  is_system   boolean NOT NULL DEFAULT false,  -- seeded values the app relies on ('Other')
  is_active   boolean NOT NULL DEFAULT true,
  UNIQUE (list_code, value)
);

-- FR-SPEC-05. Standard sizes plus 'ONE' for unsized items.
CREATE TABLE sizes (
  code        text PRIMARY KEY,           -- S, M, L, XL, 2XL ... 6XL, ONE
  alt_label   text,                       -- XXL, XXXL (BR-11)
  sort_order  int  NOT NULL,
  CONSTRAINT uq_sizes_sort UNIQUE (sort_order) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE size_sets (
  id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name  text NOT NULL UNIQUE              -- 'Garment S-6XL', 'Waist 28-44', 'No size'
);
CREATE TABLE size_set_sizes (
  size_set_id  bigint NOT NULL REFERENCES size_sets(id) ON DELETE CASCADE,
  size_code    text   NOT NULL REFERENCES sizes(code),
  PRIMARY KEY (size_set_id, size_code)
);

-- One unit list (review item 30).
CREATE TABLE units (
  code             text PRIMARY KEY,       -- Pcs, Pairs, Nos, Sets
  quotation_label  text NOT NULL,          -- Each, Pair, Each, Set
  sort_order       int  NOT NULL DEFAULT 0
);

-- FR-SPEC-01. Styles and their fields (Admin can add fields).
CREATE TABLE styles (
  code                text PRIMARY KEY,    -- vest, jacket, trouser, coverall, long_coat, other
  name                text NOT NULL,
  size_chart_heading  text NOT NULL,       -- 'SIZE CHART OF VEST'
  sort_order          int  NOT NULL DEFAULT 0,
  is_active           boolean NOT NULL DEFAULT true
);
CREATE TABLE spec_fields (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  style_code   text NOT NULL REFERENCES styles(code),
  field_key    text NOT NULL CHECK (field_key ~ '^[a-z_]+$'),  -- upper_pocket
  label        text NOT NULL,                                  -- UPPER POCKET
  sort_order   int  NOT NULL DEFAULT 0,
  is_header    boolean NOT NULL DEFAULT false,  -- FABRIC/TAPE sit in the sample sheet header
  is_active    boolean NOT NULL DEFAULT true,
  UNIQUE (style_code, field_key)
);
-- FR-SPEC-02. Suggestions learnt from earlier entries.
CREATE TABLE spec_suggestions (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  field_key   text NOT NULL,
  value       text NOT NULL,
  use_count   int  NOT NULL DEFAULT 1,
  last_used   timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX ux_spec_suggestions ON spec_suggestions(field_key, lower(value));

-- FR-PRD-04. Configurable stages; 'waiting' and 'ready' are fixed.
CREATE TABLE production_stages (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name         text NOT NULL UNIQUE,
  sort_order   int  NOT NULL,
  fixed_role   text UNIQUE CHECK (fixed_role IN ('waiting','ready')),
  is_active    boolean NOT NULL DEFAULT true,
  CONSTRAINT fixed_stage_active CHECK (fixed_role IS NULL OR is_active),
  CONSTRAINT uq_stage_sort UNIQUE (sort_order) DEFERRABLE INITIALLY DEFERRED  -- Admin reorders swap values
);

-- =====================================================================
-- 2. Masters: fabrics, products, size charts, transporters
-- =====================================================================

-- FR-MST-02. Also feeds the TDS (FR-TDS-01).
CREATE TABLE fabrics (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name                 text NOT NULL,                     -- FLAMELIGHT IFR-200
  kind                 text NOT NULL CHECK (kind IN ('fr','hivis')),
  fibre_blend          text,
  gsm                  int CHECK (gsm > 0),
  gsm_tolerance        text,                              -- '+ 5%'
  weave                text,                              -- Twill, Plain, Satin 4/1, Knitted mesh
  fabric_type          text,                              -- Knitted Mesh (TDS)
  colours              text,
  standards            jsonb NOT NULL DEFAULT '[]'::jsonb  -- [{"property":"Flame Resistance","standard":"EN ISO 11612:2015 (A1, A2, B1, C1 & F1)"}]
                         CHECK (jsonb_typeof(standards) = 'array'),
  accessories          jsonb NOT NULL DEFAULT '[]'::jsonb  -- ["IFR Thread (Make: COATS)", ...]
                         CHECK (jsonb_typeof(accessories) = 'array'),
  wash_care            text[] NOT NULL DEFAULT '{}',
  garment_types        text[] NOT NULL DEFAULT '{}',      -- Coverall, Jacket, Trouser, Long Coat
  fabric_image_id      bigint REFERENCES files(id),
  is_active            boolean NOT NULL DEFAULT true,
  created_at           timestamptz NOT NULL DEFAULT now(),
  created_by           bigint REFERENCES users(id),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  updated_by           bigint REFERENCES users(id),
  version              int NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX ux_fabrics_name ON fabrics(lower(name));

-- FR-TDS-03. Measurement columns and rows kept together, edited as one sheet.
CREATE TABLE size_charts (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name             text NOT NULL,
  style_code       text NOT NULL REFERENCES styles(code),
  unit_label       text NOT NULL DEFAULT 'Inches',
  columns          jsonb NOT NULL CHECK (jsonb_typeof(columns) = 'array'),  -- [{"key":"A","label":"Vest Exterior Chest Circumference"}]
  rows             jsonb NOT NULL CHECK (jsonb_typeof(rows) = 'array'),     -- [{"size":"S","A":"41.0","C":"25.0"}]
  tolerance_note   text,
  created_at       timestamptz NOT NULL DEFAULT now(),
  created_by       bigint REFERENCES users(id),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  updated_by       bigint REFERENCES users(id),
  version          int NOT NULL DEFAULT 1
);

-- FR-MST-01. HSN/GST per product (Q-26).
CREATE TABLE products (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name              text NOT NULL,
  style_code        text REFERENCES styles(code),
  category          text NOT NULL CHECK (category IN ('fr','hivis','bought_in')),
  default_supply    text NOT NULL CHECK (default_supply IN ('make','buy_in')),
  hsn               text CHECK (hsn ~ '^[0-9]{4,8}$'),
  gst_rate          numeric(5,2) CHECK (gst_rate BETWEEN 0 AND 40),
  unit_code         text NOT NULL REFERENCES units(code),
  size_set_id       bigint REFERENCES size_sets(id),
  pcs_per_carton    int CHECK (pcs_per_carton > 0),      -- Q-17
  default_fabric_id bigint REFERENCES fabrics(id),
  default_spec      jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(default_spec) = 'object'),
  sketch_file_id    bigint REFERENCES files(id),
  fabric_photo_id   bigint REFERENCES files(id),
  size_chart_id     bigint REFERENCES size_charts(id),
  needs_setup       boolean NOT NULL DEFAULT false,      -- typed product, HSN/GST not yet set (FR-SPEC-07)
  is_active         boolean NOT NULL DEFAULT true,
  created_at        timestamptz NOT NULL DEFAULT now(),
  created_by        bigint REFERENCES users(id),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  updated_by        bigint REFERENCES users(id),
  version           int NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX ux_products_name ON products(lower(name));
CREATE INDEX ix_products_name_trgm ON products USING gin (name gin_trgm_ops);

-- FR-MST-03, FR-TRK-06 (API tracking per transporter, Q-14).
CREATE TABLE transporters (
  id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name                  text NOT NULL,
  contact_name          text,
  phone                 text,
  email                 text,
  tracking_type         text NOT NULL DEFAULT 'none' CHECK (tracking_type IN ('api','website','none')),
  tracking_url_template text,                   -- https://.../track?gr={gr_no}
  api_adapter           text,                   -- code name of the integration, e.g. 'dtdc'
  api_config            jsonb NOT NULL DEFAULT '{}'::jsonb,  -- non-secret settings; secrets live in server env
  default_transit_days  int NOT NULL DEFAULT 5 CHECK (default_transit_days BETWEEN 0 AND 60),
  is_active             boolean NOT NULL DEFAULT true,
  created_at            timestamptz NOT NULL DEFAULT now(),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  updated_by            bigint REFERENCES users(id),
  version               int NOT NULL DEFAULT 1,
  CONSTRAINT api_needs_adapter CHECK (tracking_type <> 'api' OR api_adapter IS NOT NULL),
  CONSTRAINT website_needs_url CHECK (tracking_type <> 'website' OR tracking_url_template IS NOT NULL)
);
CREATE UNIQUE INDEX ux_transporters_name ON transporters(lower(name));

-- FR-DSP-08. Transit days by destination state.
CREATE TABLE transporter_transit_days (
  transporter_id  bigint NOT NULL REFERENCES transporters(id) ON DELETE CASCADE,
  state           text   NOT NULL,
  days            int    NOT NULL CHECK (days BETWEEN 0 AND 60),
  PRIMARY KEY (transporter_id, state)
);

-- =====================================================================
-- 3. Customers, plants, contacts, addresses  (FR-CUS-01..07)
-- =====================================================================

CREATE TABLE customers (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name                text NOT NULL,                     -- ABC Limited
  print_name          text NOT NULL,                     -- M/s ABC Limited
  gstin               char(15) CHECK (gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'),
  industry_id         bigint REFERENCES list_values(id),
  website             text,
  account_handler_id  bigint NOT NULL REFERENCES users(id),
  status              text NOT NULL DEFAULT 'prospect' CHECK (status IN ('prospect','client')),
  became_client_at    timestamptz,
  busy_ledger_name    text,
  busy_ledger_code    text,
  busy_sync_status    text NOT NULL DEFAULT 'not_needed'
                        CHECK (busy_sync_status IN ('not_needed','pending','synced','failed')),
  busy_sync_error     text,
  merged_into_id      bigint REFERENCES customers(id),   -- FR-CUS-05
  import_run_id       bigint,                            -- go-live import that created it (FK below)
  notes               text,
  created_at          timestamptz NOT NULL DEFAULT now(),
  created_by          bigint NOT NULL REFERENCES users(id),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  updated_by          bigint REFERENCES users(id),
  version             int NOT NULL DEFAULT 1,
  deleted_at          timestamptz,
  deleted_by          bigint REFERENCES users(id),
  CONSTRAINT client_has_date CHECK (status = 'prospect' OR became_client_at IS NOT NULL),
  CONSTRAINT not_merged_into_self CHECK (merged_into_id IS NULL OR merged_into_id <> id)
);
-- Not unique: FR-CUS-05 warns about duplicates (Busy can hold two ledgers for one GSTIN).
CREATE INDEX ix_customers_gstin ON customers(gstin) WHERE gstin IS NOT NULL;
CREATE INDEX ix_customers_name_trgm ON customers USING gin (name gin_trgm_ops);
CREATE INDEX ix_customers_handler ON customers(account_handler_id);

-- FR-CUS-02. Sites can be created from a BOQ with no address yet.
CREATE TABLE customer_plants (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id  bigint NOT NULL REFERENCES customers(id),
  code         citext NOT NULL,             -- MUM, BLR-CDC
  name         text,
  city         text,
  state        text,
  is_active    boolean NOT NULL DEFAULT true,
  created_at   timestamptz NOT NULL DEFAULT now(),
  created_by   bigint REFERENCES users(id),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  version      int NOT NULL DEFAULT 1,
  UNIQUE (customer_id, code)
);

-- FR-CUS-03. Mobile is checked, telephone is free format (BR-10).
CREATE TABLE contacts (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id    bigint NOT NULL REFERENCES customers(id),
  plant_id       bigint REFERENCES customer_plants(id),
  full_name      text NOT NULL,
  designation    text,
  department_id  bigint REFERENCES list_values(id),
  level          text CHECK (level IN ('junior','mid','hod')),
  -- App strips spaces, dashes, +91 and a leading 0 before saving (BR-10).
  mobile         text CHECK (mobile ~ '^[6-9][0-9]{9}$'),
  mobile_alt     text CHECK (mobile_alt ~ '^[6-9][0-9]{9}$'),
  telephone      text,
  email          citext CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  is_primary     boolean NOT NULL DEFAULT false,
  is_active      boolean NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     bigint REFERENCES users(id),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  updated_by     bigint REFERENCES users(id),
  version        int NOT NULL DEFAULT 1,
  deleted_at     timestamptz
);
CREATE INDEX ix_contacts_customer ON contacts(customer_id);
CREATE INDEX ix_contacts_mobile ON contacts(mobile);
CREATE INDEX ix_contacts_name_trgm ON contacts USING gin (full_name gin_trgm_ops);

-- FR-CUS-04. Billing and delivery addresses. Bill-to and ship-to can differ.
CREATE TABLE addresses (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id     bigint NOT NULL REFERENCES customers(id),
  plant_id        bigint REFERENCES customer_plants(id),
  label           text NOT NULL,                     -- 'Bengaluru site'
  kind            text NOT NULL CHECK (kind IN ('billing','delivery','both')),
  print_name      text NOT NULL,                     -- M/s ABC Limited
  line1           text NOT NULL,
  line2           text,
  line3           text,
  city            text NOT NULL,
  state           text NOT NULL,
  pin             char(6) NOT NULL CHECK (pin ~ '^[1-9][0-9]{5}$'),
  telephone       text,
  attention_name  text,                              -- Kind Attention
  contact_id      bigint REFERENCES contacts(id),
  gstin           char(15) CHECK (gstin ~ '^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'),
  is_active       boolean NOT NULL DEFAULT true,
  created_at      timestamptz NOT NULL DEFAULT now(),
  created_by      bigint REFERENCES users(id),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  version         int NOT NULL DEFAULT 1
);
CREATE INDEX ix_addresses_customer ON addresses(customer_id);

-- =====================================================================
-- 4. Leads, BOQ, activities  (FR-LEAD-01..08, FR-ACT-01..04)
-- =====================================================================

CREATE TABLE leads (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  lead_no              text NOT NULL UNIQUE,                -- series 'lead'
  customer_id          bigint NOT NULL REFERENCES customers(id),
  plant_id             bigint REFERENCES customer_plants(id),
  account_handler_id   bigint NOT NULL REFERENCES users(id),
  received_via         text NOT NULL CHECK (received_via IN ('mail','phone','whatsapp','visit','other')),
  inquiry_date         date NOT NULL,
  source_id            bigint REFERENCES list_values(id),
  reference_text       text,                                -- 'By Mail 28-09-2026' (printed on quotation)
  customer_asks        text,                                -- what to include in the quotation
  is_boq               boolean NOT NULL DEFAULT false,
  stage                text NOT NULL DEFAULT 'new' CHECK (stage IN
                         ('new','meeting_done','sample_sent','trial','approval_pending',
                          'rfq_received','quoted','negotiation','won','lost')),
  stage_before_lost    text CHECK (stage_before_lost IN
                         ('new','meeting_done','sample_sent','trial','approval_pending',
                          'rfq_received','quoted','negotiation')),
  lost_reason_id       bigint REFERENCES list_values(id),
  lost_note            text,
  lost_at              timestamptz,
  won_at               timestamptz,
  next_followup_date   date,
  last_activity_at     timestamptz,
  import_run_id        bigint,                              -- FK below
  notes                text,
  created_at           timestamptz NOT NULL DEFAULT now(),
  created_by           bigint NOT NULL REFERENCES users(id),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  updated_by           bigint REFERENCES users(id),
  version              int NOT NULL DEFAULT 1,
  deleted_at           timestamptz,
  deleted_by           bigint REFERENCES users(id),
  -- FR-LEAD-06: Lost needs reason + note; BR-04: Won is final.
  CONSTRAINT lost_needs_reason CHECK (stage <> 'lost' OR (lost_reason_id IS NOT NULL AND lost_note IS NOT NULL AND lost_at IS NOT NULL AND stage_before_lost IS NOT NULL)),
  CONSTRAINT won_has_date      CHECK (stage <> 'won'  OR won_at IS NOT NULL),
  -- FR-LEAD-05: open leads carry a follow-up date.
  CONSTRAINT open_has_followup CHECK (stage IN ('won','lost') OR next_followup_date IS NOT NULL)
);
CREATE INDEX ix_leads_customer ON leads(customer_id);
CREATE INDEX ix_leads_handler_stage ON leads(account_handler_id, stage) WHERE deleted_at IS NULL;
CREATE INDEX ix_leads_followup ON leads(next_followup_date) WHERE stage NOT IN ('won','lost') AND deleted_at IS NULL;

CREATE TABLE lead_contacts (
  lead_id     bigint NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
  contact_id  bigint NOT NULL REFERENCES contacts(id),
  PRIMARY KEY (lead_id, contact_id)
);

CREATE TABLE lead_stage_history (
  id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  lead_id     bigint NOT NULL REFERENCES leads(id),
  from_stage  text,
  to_stage    text NOT NULL,
  is_auto     boolean NOT NULL DEFAULT false,   -- moved by an event (FR-LEAD-04)
  reason      text,
  changed_by  bigint NOT NULL REFERENCES users(id),
  changed_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ix_lead_stage_history ON lead_stage_history(lead_id, changed_at);

-- FR-LEAD-02/03. One row per product line or BOQ row; charge rows such as Transportation.
CREATE TABLE lead_lines (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  lead_id         bigint NOT NULL REFERENCES leads(id) ON DELETE CASCADE,
  line_no         int    NOT NULL,
  line_kind       text   NOT NULL DEFAULT 'product' CHECK (line_kind IN ('product','charge')),
  product_id      bigint REFERENCES products(id),
  description     text   NOT NULL,
  make_standard   text,                             -- 'Approved Make & Standard' column
  style_code      text REFERENCES styles(code),
  supply          text CHECK (supply IN ('make','buy_in')),
  qty             numeric(12,2) CHECK (qty >= 0),   -- zero-qty BOQ rows are kept (FR-LEAD-03)
  unit_code       text REFERENCES units(code),
  sizes           jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(sizes) = 'object'),  -- {"M":10,"L":5}
  target_price    numeric(14,2) CHECK (target_price >= 0),
  spec            jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(spec) = 'object'),
  fabric_id       bigint REFERENCES fabrics(id),
  boq_row_no      int,
  remarks         text,
  import_flag     text,                             -- 'non-numeric qty', 'site total mismatch', ...
  UNIQUE (lead_id, line_no),
  CONSTRAINT product_line_has_supply CHECK (line_kind = 'charge' OR supply IS NOT NULL)
);

-- FR-LEAD-03. Site-wise BOQ quantities.
CREATE TABLE lead_line_site_qty (
  lead_line_id  bigint NOT NULL REFERENCES lead_lines(id) ON DELETE CASCADE,
  plant_id      bigint NOT NULL REFERENCES customer_plants(id),
  qty           numeric(12,2) NOT NULL CHECK (qty >= 0),
  PRIMARY KEY (lead_line_id, plant_id)
);

-- FR-ACT-01/02. Always tied to a customer; optionally to a lead, order, shipment, invoice.
CREATE TABLE activities (
  id                     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  activity_type          text NOT NULL CHECK (activity_type IN
                           ('call','meeting','whatsapp','email','sample_feedback','payment_followup','note')),
  customer_id            bigint NOT NULL REFERENCES customers(id),
  lead_id                bigint REFERENCES leads(id),
  order_id               bigint,               -- FK added after orders
  shipment_id            bigint,               -- FK added after shipments
  invoice_id             bigint,               -- FK added after invoices
  occurred_at            timestamptz NOT NULL,
  customer_people_text   text,                 -- typed names not in contacts
  place                  text,
  discussed              text NOT NULL,
  outcome                text,
  next_step              text,
  next_followup_date     date,
  promised_payment_date  date,                 -- FR-PAY-04
  recording_file_id      bigint REFERENCES files(id),
  ai_job_id              bigint,               -- FK added after ai_jobs
  created_at             timestamptz NOT NULL DEFAULT now(),
  created_by             bigint NOT NULL REFERENCES users(id),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  updated_by             bigint REFERENCES users(id),
  version                int NOT NULL DEFAULT 1,
  deleted_at             timestamptz
);
CREATE INDEX ix_activities_customer ON activities(customer_id, occurred_at DESC);
CREATE INDEX ix_activities_lead ON activities(lead_id, occurred_at DESC) WHERE lead_id IS NOT NULL;
CREATE INDEX ix_activities_followup ON activities(next_followup_date) WHERE next_followup_date IS NOT NULL;

CREATE TABLE activity_contacts (
  activity_id  bigint NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
  contact_id   bigint NOT NULL REFERENCES contacts(id),
  PRIMARY KEY (activity_id, contact_id)
);
CREATE TABLE activity_users (
  activity_id  bigint NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
  user_id      bigint NOT NULL REFERENCES users(id),
  PRIMARY KEY (activity_id, user_id)
);

-- FR-ACT-03, FR-DOC-03 (and the later PO reader). AI never saves on its own (NFR-14).
CREATE TABLE ai_jobs (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind          text NOT NULL CHECK (kind IN ('meeting_summary','email_sort','boq_read','po_read')),
  file_id       bigint NOT NULL REFERENCES files(id),
  status        text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','running','done','failed')),
  result        jsonb,
  error_text    text,
  requested_by  bigint NOT NULL REFERENCES users(id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  finished_at   timestamptz,
  CONSTRAINT failed_has_error CHECK (status <> 'failed' OR error_text IS NOT NULL)
);
ALTER TABLE activities ADD CONSTRAINT fk_activities_ai FOREIGN KEY (ai_job_id) REFERENCES ai_jobs(id);

-- =====================================================================
-- 5. Sample sheets, TDS, quotations, cost sheets  (FR-SMP, FR-TDS, FR-QUO, FR-COST)
-- =====================================================================

-- FR-SMP-01..05. Revision 0 = 0228, revision 1 = 0228-R1 (BR-05).
CREATE TABLE sample_sheets (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  base_number       text NOT NULL,                 -- 0228
  revision          int  NOT NULL DEFAULT 0 CHECK (revision >= 0),
  revised_from_id   bigint REFERENCES sample_sheets(id),
  lead_id           bigint NOT NULL REFERENCES leads(id),
  customer_id       bigint NOT NULL REFERENCES customers(id),
  sheet_date        date NOT NULL,
  item_code         text,
  fabric_text       text,                          -- header FABRIC
  fabric_id         bigint REFERENCES fabrics(id),
  tape_text         text,                          -- header REFLECTIVE TAPE
  status            text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','made','sent','feedback_received','cancelled')),
  sent_on           date,
  sent_via          text CHECK (sent_via IN ('courier','hand')),
  courier_name      text,
  docket_no         text,
  picture_file_id   bigint REFERENCES files(id),
  notes             text,
  first_printed_at  timestamptz,                   -- after this the sheet is frozen
  created_at        timestamptz NOT NULL DEFAULT now(),
  created_by        bigint NOT NULL REFERENCES users(id),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  updated_by        bigint REFERENCES users(id),
  version           int NOT NULL DEFAULT 1,
  deleted_at        timestamptz,
  UNIQUE (base_number, revision),
  CONSTRAINT sent_has_date CHECK (status NOT IN ('sent','feedback_received') OR sent_on IS NOT NULL),
  CONSTRAINT courier_has_docket CHECK (sent_via IS DISTINCT FROM 'courier' OR docket_no IS NOT NULL),  -- R-04
  CONSTRAINT revision_has_parent CHECK ((revision = 0) = (revised_from_id IS NULL))
);
CREATE INDEX ix_sample_sheets_lead ON sample_sheets(lead_id);

CREATE TABLE sample_sheet_garments (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sample_sheet_id  bigint NOT NULL REFERENCES sample_sheets(id) ON DELETE CASCADE,
  sort_order       int    NOT NULL,
  style_code       text   NOT NULL REFERENCES styles(code),
  spec             jsonb  NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(spec) = 'object'),
  sizes            jsonb  NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(sizes) = 'object'),  -- {"L":1}
  UNIQUE (sample_sheet_id, sort_order)
);

-- FR-SMP-03. Purchase and Safety recorded separately.
CREATE TABLE sample_approvals (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  sample_sheet_id  bigint NOT NULL REFERENCES sample_sheets(id),
  approval_type    text NOT NULL CHECK (approval_type IN ('purchase','safety')),
  result           text NOT NULL CHECK (result IN ('approved','rejected','changes_asked')),
  decided_on       date NOT NULL,
  contact_id       bigint REFERENCES contacts(id),
  person_name      text,
  remarks          text,
  created_at       timestamptz NOT NULL DEFAULT now(),
  created_by       bigint NOT NULL REFERENCES users(id),
  UNIQUE (sample_sheet_id, approval_type),
  CONSTRAINT approval_has_person CHECK (contact_id IS NOT NULL OR person_name IS NOT NULL)
);

-- FR-TDS-01..04. Technical data lives in its own fields (data jsonb), pre-filled from the spec.
CREATE TABLE tds_sheets (
  id                  bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  base_number         text NOT NULL,                -- A-337
  revision            int  NOT NULL DEFAULT 0 CHECK (revision >= 0),
  revised_from_id     bigint REFERENCES tds_sheets(id),
  lead_id             bigint NOT NULL REFERENCES leads(id),
  customer_id         bigint NOT NULL REFERENCES customers(id),
  sample_sheet_id     bigint REFERENCES sample_sheets(id),
  product_id          bigint REFERENCES products(id),
  fabric_id           bigint REFERENCES fabrics(id),
  style_code          text NOT NULL REFERENCES styles(code),
  status              text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','sent','superseded','cancelled')),
  sent_on             date,
  sent_via            text,
  sketch_file_id      bigint REFERENCES files(id),
  fabric_image_id     bigint REFERENCES files(id),
  data                jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(data) = 'object'),
  wash_care           text[] NOT NULL DEFAULT '{}',
  size_chart_heading  text,
  size_chart          jsonb CHECK (size_chart IS NULL OR jsonb_typeof(size_chart) = 'object'),  -- copy of size_charts row
  created_at          timestamptz NOT NULL DEFAULT now(),
  created_by          bigint NOT NULL REFERENCES users(id),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  updated_by          bigint REFERENCES users(id),
  version             int NOT NULL DEFAULT 1,
  deleted_at          timestamptz,
  UNIQUE (base_number, revision),
  CONSTRAINT tds_sent_has_date CHECK (status <> 'sent' OR sent_on IS NOT NULL),
  CONSTRAINT tds_revision_has_parent CHECK ((revision = 0) = (revised_from_id IS NULL))
);
CREATE INDEX ix_tds_lead ON tds_sheets(lead_id);

-- FR-QUO-01..06. Snapshots keep what the customer received (BR-05).
CREATE TABLE quotations (
  id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  base_number           text NOT NULL,                 -- 3200
  revision              int  NOT NULL DEFAULT 0 CHECK (revision >= 0),
  revised_from_id       bigint REFERENCES quotations(id),
  lead_id               bigint NOT NULL REFERENCES leads(id),
  customer_id           bigint NOT NULL REFERENCES customers(id),
  quote_date            date NOT NULL,
  billing_address_id    bigint REFERENCES addresses(id),
  to_snapshot           jsonb NOT NULL DEFAULT '{}'::jsonb,  -- company + address as printed
  reference_text        text,
  attention_contact_id  bigint REFERENCES contacts(id),
  attention_snapshot    jsonb NOT NULL DEFAULT '{}'::jsonb,  -- name, mobile, email
  account_handler_id    bigint NOT NULL REFERENCES users(id),
  handler_phone         text,
  is_boq                boolean NOT NULL DEFAULT false,
  status                text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','sent','accepted','lost','superseded','cancelled')),
  valid_until           date NOT NULL,
  sent_on               date,
  sent_via              text,
  terms                 jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(terms) = 'array'),
  transport_mode        text NOT NULL DEFAULT 'none' CHECK (transport_mode IN ('none','all_locations','per_location')),
  transport_amount      numeric(14,2) CHECK (transport_amount >= 0),
  subtotal              numeric(14,2),
  gst_total             numeric(14,2),
  grand_total           numeric(14,2),
  signatory_name        text,
  signatory_title       text,
  created_at            timestamptz NOT NULL DEFAULT now(),
  created_by            bigint NOT NULL REFERENCES users(id),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  updated_by            bigint REFERENCES users(id),
  version               int NOT NULL DEFAULT 1,
  deleted_at            timestamptz,
  UNIQUE (base_number, revision),
  CONSTRAINT quote_valid_after_date CHECK (valid_until >= quote_date),
  -- An order may accept a quotation nobody marked Sent; only Sent itself needs the date.
  CONSTRAINT quote_sent_has_date CHECK (status <> 'sent' OR sent_on IS NOT NULL),
  CONSTRAINT quote_revision_has_parent CHECK ((revision = 0) = (revised_from_id IS NULL))
);
CREATE INDEX ix_quotations_lead ON quotations(lead_id);
CREATE INDEX ix_quotations_customer ON quotations(customer_id);
CREATE INDEX ix_quotations_expiry ON quotations(valid_until) WHERE status = 'sent';

CREATE TABLE quotation_lines (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  quotation_id     bigint NOT NULL REFERENCES quotations(id) ON DELETE CASCADE,
  line_no          int    NOT NULL,
  lead_line_id     bigint REFERENCES lead_lines(id),
  product_id       bigint REFERENCES products(id),
  item_name        text   NOT NULL,                 -- REFLECTIVE SAFETY VEST
  spec             jsonb  NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(spec) = 'object'),
  spec_bullets     text[] NOT NULL DEFAULT '{}',    -- printed bullets
  make_brand       text,                            -- INLIGHT, 3M, Karam
  sample_enclosed  boolean NOT NULL DEFAULT false,
  sample_sheet_id  bigint REFERENCES sample_sheets(id),
  sample_no_text   text,
  image_file_id    bigint REFERENCES files(id),
  unit_code        text   NOT NULL REFERENCES units(code),
  price            numeric(14,2) NOT NULL CHECK (price >= 0),
  qty              numeric(12,2) CHECK (qty >= 0),
  line_total       numeric(14,2),
  gst_rate         numeric(5,2) CHECK (gst_rate BETWEEN 0 AND 40),
  hsn              text,
  UNIQUE (quotation_id, line_no)
);

CREATE TABLE quotation_line_site_qty (
  quotation_line_id  bigint NOT NULL REFERENCES quotation_lines(id) ON DELETE CASCADE,
  plant_id           bigint NOT NULL REFERENCES customer_plants(id),
  qty                numeric(12,2) NOT NULL CHECK (qty >= 0),
  PRIMARY KEY (quotation_line_id, plant_id)
);

-- FR-COST-01. Visible to everyone (decided 30 Nov).
CREATE TABLE cost_sheets (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  lead_line_id       bigint REFERENCES lead_lines(id),
  quotation_line_id  bigint REFERENCES quotation_lines(id),
  overhead_pct       numeric(5,2) NOT NULL DEFAULT 0 CHECK (overhead_pct BETWEEN 0 AND 100),
  margin_pct         numeric(5,2) NOT NULL DEFAULT 0 CHECK (margin_pct BETWEEN 0 AND 100),
  final_price        numeric(14,2) NOT NULL CHECK (final_price >= 0),
  notes              text,
  created_at         timestamptz NOT NULL DEFAULT now(),
  created_by         bigint NOT NULL REFERENCES users(id),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  version            int NOT NULL DEFAULT 1,
  CONSTRAINT cost_sheet_one_owner CHECK (num_nonnulls(lead_line_id, quotation_line_id) = 1)
);
CREATE TABLE cost_sheet_items (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  cost_sheet_id  bigint NOT NULL REFERENCES cost_sheets(id) ON DELETE CASCADE,
  sort_order     int    NOT NULL,
  head           text   NOT NULL CHECK (head IN ('fabric','tape','closure','thread','label','logo','stitching','packing','other')),
  description    text,
  qty            numeric(12,3) NOT NULL DEFAULT 1 CHECK (qty >= 0),
  rate           numeric(14,2) NOT NULL DEFAULT 0 CHECK (rate >= 0),
  amount         numeric(14,2) GENERATED ALWAYS AS (round(qty * rate, 2)) STORED
);


-- =====================================================================
-- 6. Rate contracts, orders, sites, amendments, reminders, buy-in
--    (FR-RC-01, FR-ORD-01..10, FR-BUY, FR-REM, FR-AMD, FR-HOLD, FR-CAN)
-- =====================================================================

CREATE TABLE rate_contracts (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id   bigint NOT NULL REFERENCES customers(id),
  contract_no   text   NOT NULL,
  start_date    date   NOT NULL,
  end_date      date   NOT NULL,
  file_id       bigint REFERENCES files(id),
  notes         text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  created_by    bigint NOT NULL REFERENCES users(id),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  version       int NOT NULL DEFAULT 1,
  deleted_at    timestamptz,
  UNIQUE (customer_id, contract_no),
  CONSTRAINT rc_dates CHECK (end_date > start_date AND end_date <= start_date + interval '3 years 1 day')
);
CREATE TABLE rate_contract_plants (
  rate_contract_id  bigint NOT NULL REFERENCES rate_contracts(id) ON DELETE CASCADE,
  plant_id          bigint NOT NULL REFERENCES customer_plants(id),
  PRIMARY KEY (rate_contract_id, plant_id)
);
CREATE TABLE rate_contract_items (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  rate_contract_id  bigint NOT NULL REFERENCES rate_contracts(id) ON DELETE CASCADE,
  product_id        bigint REFERENCES products(id),
  description       text   NOT NULL,
  spec              jsonb  NOT NULL DEFAULT '{}'::jsonb,
  unit_code         text   NOT NULL REFERENCES units(code),
  rate              numeric(14,2) NOT NULL CHECK (rate >= 0),
  total_qty         numeric(12,2) CHECK (total_qty > 0)
);

-- FR-ORD-03. Order status (PRD section 6) is set by the app from its jobs,
-- buy-in lines, sites and invoices, and stored for fast lists.
-- Hold is a flag on top of the status: a held order keeps its status, leaves
-- the queue, and its jobs are frozen (FR-HOLD-01).
CREATE TABLE orders (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_no             text NOT NULL UNIQUE,                  -- series 'order'
  customer_id          bigint NOT NULL REFERENCES customers(id),
  lead_id              bigint REFERENCES leads(id),           -- NULL = repeat order, no lead
  plant_id             bigint REFERENCES customer_plants(id),
  account_handler_id   bigint NOT NULL REFERENCES users(id),
  po_ref_type          text NOT NULL CHECK (po_ref_type IN ('po_number','by_mail','by_phone')),
  customer_po_no       text,
  po_date              date NOT NULL,
  received_date        date NOT NULL,
  bill_to_address_id   bigint REFERENCES addresses(id),
  bill_to_snapshot     jsonb NOT NULL DEFAULT '{}'::jsonb,
  rate_contract_id     bigint REFERENCES rate_contracts(id),
  quotation_id         bigint REFERENCES quotations(id),
  payment_terms        text,
  credit_days          int  NOT NULL DEFAULT 45 CHECK (credit_days BETWEEN 0 AND 365),
  freight_term         text NOT NULL DEFAULT 'extra_actual' CHECK (freight_term IN ('paid','to_pay','extra_actual')),
  freight_amount       numeric(14,2) CHECK (freight_amount >= 0),
  dp_date              date NOT NULL,                          -- delivery date
  ld_applicable        boolean NOT NULL DEFAULT false,
  ld_pct_per_week      numeric(5,2) CHECK (ld_pct_per_week > 0 AND ld_pct_per_week <= 100),
  ld_max_pct           numeric(5,2) CHECK (ld_max_pct > 0 AND ld_max_pct <= 100),
  ld_terms             text,
  po_file_id           bigint REFERENCES files(id),
  status               text NOT NULL CHECK (status IN
                         ('not_in_queue','waiting','in_production','buying','ready_to_pack',
                          'partly_dispatched','dispatched','delivered','paid','closed','cancelled')),
  not_in_queue_reason  text,
  is_on_hold           boolean NOT NULL DEFAULT false,
  hold_reason_id       bigint REFERENCES list_values(id),
  hold_note            text,
  held_at              timestamptz,
  held_by              bigint REFERENCES users(id),
  cancelled_at         timestamptz,
  cancelled_by         bigint REFERENCES users(id),
  cancel_reason_id     bigint REFERENCES list_values(id),
  cancel_note          text,
  closed_at            timestamptz,
  import_run_id        bigint,                                 -- FK below
  notes                text,
  created_at           timestamptz NOT NULL DEFAULT now(),
  created_by           bigint NOT NULL REFERENCES users(id),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  updated_by           bigint REFERENCES users(id),
  version              int NOT NULL DEFAULT 1,
  deleted_at           timestamptz,
  deleted_by           bigint REFERENCES users(id),
  CONSTRAINT po_number_required   CHECK (po_ref_type <> 'po_number' OR nullif(trim(customer_po_no), '') IS NOT NULL),
  CONSTRAINT po_dates             CHECK (received_date >= po_date),                -- BR-07
  CONSTRAINT dp_after_po          CHECK (dp_date >= po_date),                      -- R-05
  CONSTRAINT ld_terms_complete    CHECK (NOT ld_applicable OR (ld_pct_per_week IS NOT NULL AND ld_max_pct IS NOT NULL)),
  CONSTRAINT hold_has_reason      CHECK (NOT is_on_hold OR (hold_reason_id IS NOT NULL AND held_at IS NOT NULL AND held_by IS NOT NULL)),
  CONSTRAINT cancelled_fields     CHECK ((status = 'cancelled') = (cancelled_at IS NOT NULL)
                                         AND (cancelled_at IS NULL OR (cancelled_by IS NOT NULL AND cancel_reason_id IS NOT NULL))),
  CONSTRAINT not_held_if_cancelled CHECK (NOT (is_on_hold AND status = 'cancelled')),
  CONSTRAINT queue_skip_reason    CHECK (status <> 'not_in_queue' OR not_in_queue_reason IS NOT NULL)
);
-- FR-ORD-04: same customer PO number cannot be entered twice (cancelled orders excluded).
CREATE UNIQUE INDEX ux_orders_customer_po ON orders(customer_id, lower(customer_po_no))
  WHERE po_ref_type = 'po_number' AND status <> 'cancelled' AND deleted_at IS NULL;
CREATE INDEX ix_orders_customer ON orders(customer_id);
CREATE INDEX ix_orders_lead ON orders(lead_id) WHERE lead_id IS NOT NULL;
CREATE INDEX ix_orders_handler ON orders(account_handler_id);
CREATE INDEX ix_orders_status ON orders(status) WHERE deleted_at IS NULL;
CREATE INDEX ix_orders_dp ON orders(dp_date) WHERE status NOT IN ('delivered','paid','closed','cancelled');
CREATE INDEX ix_orders_po_trgm ON orders USING gin (customer_po_no gin_trgm_ops);

ALTER TABLE activities ADD CONSTRAINT fk_activities_order FOREIGN KEY (order_id) REFERENCES orders(id);
CREATE INDEX ix_activities_order ON activities(order_id) WHERE order_id IS NOT NULL;

-- FR-ORD-05. Line quantity = sum of its sizes (deferred check in section 11).
-- Short-closed and cancelled quantities live on the site allocation (per site);
-- the line only carries the closing status and reason.
CREATE TABLE order_lines (
  id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id              bigint NOT NULL REFERENCES orders(id),
  line_no               int    NOT NULL,
  product_id            bigint REFERENCES products(id),
  description           text   NOT NULL,
  customer_item_code    text,
  supply                text   NOT NULL CHECK (supply IN ('make','buy_in')),
  style_code            text   REFERENCES styles(code),
  spec                  jsonb  NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(spec) = 'object'),
  fabric_id             bigint REFERENCES fabrics(id),
  spec_source_type      text   CHECK (spec_source_type IN ('quotation_line','sample_sheet','tds','order_line','typed')),
  spec_source_id        bigint,
  rate_contract_item_id bigint REFERENCES rate_contract_items(id),   -- FR-RC-01 quantity used
  unit_code             text   NOT NULL REFERENCES units(code),
  qty                   numeric(12,2) NOT NULL CHECK (qty > 0),
  rate                  numeric(14,2) NOT NULL CHECK (rate >= 0),
  gst_rate              numeric(5,2) CHECK (gst_rate BETWEEN 0 AND 40),
  hsn                   text,
  line_value            numeric(14,2) GENERATED ALWAYS AS (round(qty * rate, 2)) STORED,
  sizes_pending         boolean NOT NULL DEFAULT false,   -- PO gave only a total; sizes to follow (R-14)
  po_unit_note          text,                             -- e.g. 'PO in dozens: 10 dz' (R-23)
  status                text   NOT NULL DEFAULT 'open' CHECK (status IN ('open','complete','short_closed','cancelled')),
  close_reason          text,
  created_at            timestamptz NOT NULL DEFAULT now(),
  created_by            bigint NOT NULL REFERENCES users(id),
  updated_at            timestamptz NOT NULL DEFAULT now(),
  updated_by            bigint REFERENCES users(id),
  version               int NOT NULL DEFAULT 1,
  UNIQUE (order_id, line_no),
  CONSTRAINT uq_line_order UNIQUE (id, order_id),                  -- target of composite FKs
  CONSTRAINT line_closed_reason CHECK (status NOT IN ('short_closed','cancelled') OR close_reason IS NOT NULL)
);
CREATE INDEX ix_order_lines_order ON order_lines(order_id);
CREATE INDEX ix_order_lines_rc ON order_lines(rate_contract_item_id) WHERE rate_contract_item_id IS NOT NULL;

CREATE TABLE order_line_sizes (
  order_line_id  bigint NOT NULL REFERENCES order_lines(id) ON DELETE CASCADE,
  size_code      text   NOT NULL REFERENCES sizes(code),
  qty            numeric(12,2) NOT NULL CHECK (qty > 0),
  PRIMARY KEY (order_line_id, size_code)
);

-- FR-ORD-06. One row per delivery site; a single-site order has one row.
CREATE TABLE order_sites (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id             bigint NOT NULL REFERENCES orders(id),
  sort_order           int    NOT NULL,
  plant_id             bigint REFERENCES customer_plants(id),
  delivery_address_id  bigint NOT NULL REFERENCES addresses(id),
  address_snapshot     jsonb  NOT NULL,          -- exact consignee as saved (FR-DSP-09)
  contact_name         text,
  phone                text,
  bill_to_address_id   bigint REFERENCES addresses(id),   -- plant billed under its own GSTIN (R-17); NULL = order bill-to
  dp_date              date,                              -- staggered delivery (R-18); NULL = order DP
  status               text NOT NULL DEFAULT 'pending' CHECK (status IN
                         ('pending','ready','partly_dispatched','dispatched','delivered','short_closed','cancelled')),
  created_at           timestamptz NOT NULL DEFAULT now(),
  updated_at           timestamptz NOT NULL DEFAULT now(),
  version              int NOT NULL DEFAULT 1,
  UNIQUE (order_id, sort_order),
  CONSTRAINT uq_site_order UNIQUE (id, order_id)
);
CREATE INDEX ix_order_sites_order ON order_sites(order_id);

-- FR-ORD-06, BR-01. Quantity of each line for each site. Site quantities of a
-- line add up to the line quantity. Short close / cancel / already-shipped-before-
-- go-live are kept here, per site (FR-CAN-01/02, section 9 migration).
CREATE TABLE order_site_allocations (
  order_site_id        bigint NOT NULL,
  order_line_id        bigint NOT NULL,
  order_id             bigint NOT NULL,
  qty                  numeric(12,2) NOT NULL CHECK (qty > 0),
  short_closed_qty     numeric(12,2) NOT NULL DEFAULT 0 CHECK (short_closed_qty >= 0),
  cancelled_qty        numeric(12,2) NOT NULL DEFAULT 0 CHECK (cancelled_qty >= 0),
  opening_shipped_qty  numeric(12,2) NOT NULL DEFAULT 0 CHECK (opening_shipped_qty >= 0),
  PRIMARY KEY (order_site_id, order_line_id),
  FOREIGN KEY (order_site_id, order_id) REFERENCES order_sites(id, order_id) ON DELETE CASCADE,
  FOREIGN KEY (order_line_id, order_id) REFERENCES order_lines(id, order_id) ON DELETE CASCADE,
  CONSTRAINT reductions_fit CHECK (short_closed_qty + cancelled_qty + opening_shipped_qty <= qty)
);
CREATE INDEX ix_allocations_line ON order_site_allocations(order_line_id);

-- Optional size split per site (FR-ORD-06: "optionally sizes").
CREATE TABLE order_site_allocation_sizes (
  order_site_id  bigint NOT NULL,
  order_line_id  bigint NOT NULL,
  size_code      text   NOT NULL REFERENCES sizes(code),
  qty            numeric(12,2) NOT NULL CHECK (qty > 0),
  PRIMARY KEY (order_site_id, order_line_id, size_code),
  FOREIGN KEY (order_site_id, order_line_id) REFERENCES order_site_allocations(order_site_id, order_line_id) ON DELETE CASCADE
);

-- FR-AMD-01.
CREATE TABLE order_amendments (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id             bigint NOT NULL REFERENCES orders(id),
  amendment_no         text   NOT NULL,
  amendment_date       date   NOT NULL,
  file_id              bigint REFERENCES files(id),
  summary              text   NOT NULL,
  changes              jsonb  NOT NULL CHECK (jsonb_typeof(changes) = 'array'),  -- [{"field":"dp_date","old":"..","new":".."}]
  status               text   NOT NULL CHECK (status IN ('applied','pending_approval','rejected','withdrawn')),
  approval_request_id  bigint,                   -- FK added after approval_requests
  created_at           timestamptz NOT NULL DEFAULT now(),
  created_by           bigint NOT NULL REFERENCES users(id),
  UNIQUE (order_id, amendment_no),
  CONSTRAINT pending_has_request CHECK (status NOT IN ('pending_approval','rejected') OR approval_request_id IS NOT NULL)
);

-- FR-REM-01. Reminder 1, Reminder 2 ...
CREATE TABLE customer_reminders (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id         bigint NOT NULL REFERENCES orders(id),
  seq              int    NOT NULL CHECK (seq > 0),
  received_via     text   NOT NULL CHECK (received_via IN ('email','call','whatsapp','visit')),
  received_at      timestamptz NOT NULL,
  customer_person  text,
  what_said        text   NOT NULL,
  file_id          bigint REFERENCES files(id),
  created_at       timestamptz NOT NULL DEFAULT now(),
  created_by       bigint NOT NULL REFERENCES users(id),
  UNIQUE (order_id, seq)
);

-- FR-BUY-01/02. One row per Buy-in line (trigger checks the line is Buy-in).
CREATE TABLE buyin_items (
  order_line_id   bigint PRIMARY KEY REFERENCES order_lines(id) ON DELETE CASCADE,
  status          text NOT NULL DEFAULT 'to_buy' CHECK (status IN ('to_buy','ordered','received','ready','cancelled')),
  supplier_name   text,
  expected_date   date,
  received_qty    numeric(12,2) NOT NULL DEFAULT 0 CHECK (received_qty >= 0),
  received_on     date,
  ready_on        date,
  updated_at      timestamptz NOT NULL DEFAULT now(),
  updated_by      bigint REFERENCES users(id),
  version         int NOT NULL DEFAULT 1,
  CONSTRAINT ordered_has_supplier CHECK (status IN ('to_buy','cancelled') OR supplier_name IS NOT NULL),
  CONSTRAINT received_has_qty     CHECK (status NOT IN ('received','ready') OR (received_qty > 0 AND received_on IS NOT NULL)),
  CONSTRAINT ready_has_date       CHECK (status <> 'ready' OR ready_on IS NOT NULL)
);
CREATE INDEX ix_buyin_overdue ON buyin_items(expected_date) WHERE status IN ('to_buy','ordered');

-- =====================================================================
-- 7. Approvals (PRD section 6 "Actions that need Admin")
-- =====================================================================

CREATE TABLE approval_requests (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  request_type    text NOT NULL CHECK (request_type IN
                    ('priority','delete','cancel_order','cancel_line','hold','amendment',
                     'part_dispatch','short_close','over_dispatch','post_dispatch_change')),
  status          text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','withdrawn')),
  order_id        bigint REFERENCES orders(id),
  target_table    text NOT NULL,                  -- what the request acts on
  target_id       bigint NOT NULL,
  reason          text NOT NULL,
  -- priority: {"wanted_position":1,"reminder_id":9}; over_dispatch: {"extra_qty":20};
  -- part_dispatch: {"lines":[{"order_line_id":5,"qty":600}]}
  payload         jsonb NOT NULL DEFAULT '{}'::jsonb,
  requested_by    bigint NOT NULL REFERENCES users(id),
  requested_at    timestamptz NOT NULL DEFAULT now(),
  decided_by      bigint REFERENCES users(id),
  decided_at      timestamptz,
  decision_note   text,
  withdrawn_at    timestamptz,
  CONSTRAINT order_scoped        CHECK (request_type = 'delete' OR order_id IS NOT NULL),
  CONSTRAINT decided_fields      CHECK ((status IN ('approved','rejected')) = (decided_by IS NOT NULL AND decided_at IS NOT NULL)),
  CONSTRAINT withdrawn_fields    CHECK ((status = 'withdrawn') = (withdrawn_at IS NOT NULL)),
  CONSTRAINT rejection_note      CHECK (status <> 'rejected' OR decision_note IS NOT NULL),
  CONSTRAINT over_dispatch_qty   CHECK (request_type <> 'over_dispatch' OR (payload ? 'extra_qty'))
);
-- FR-PRD-10: one open priority request per order.
CREATE UNIQUE INDEX ux_one_open_priority ON approval_requests(order_id)
  WHERE request_type = 'priority' AND status = 'pending';
CREATE INDEX ix_approvals_pending ON approval_requests(requested_at) WHERE status = 'pending';
CREATE INDEX ix_approvals_order ON approval_requests(order_id);

ALTER TABLE order_amendments ADD CONSTRAINT fk_amend_request FOREIGN KEY (approval_request_id) REFERENCES approval_requests(id);

-- =====================================================================
-- 8. Production: queue, jobs, stages  (FR-PRD-01..14, BR-03)
-- =====================================================================

-- Only waiting, not-held orders are in this table (checked in section 11).
-- Positions are changed only through the queue_* functions in section 12,
-- which take a lock so two people cannot reorder at the same time.
CREATE TABLE production_queue (
  order_id    bigint PRIMARY KEY REFERENCES orders(id),
  position    int    NOT NULL CHECK (position > 0),
  joined_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_queue_position UNIQUE (position) DEFERRABLE INITIALLY DEFERRED
);

-- FR-PRD-11. Every change to the order of the queue.
CREATE TABLE queue_changes (
  id                   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id             bigint NOT NULL REFERENCES orders(id),
  change_kind          text   NOT NULL CHECK (change_kind IN
                         ('joined','priority_request','admin_move','start_out_of_turn','started','held','released','cancelled')),
  old_position         int,
  new_position         int,
  reason               text,
  requested_by         bigint REFERENCES users(id),
  approved_by          bigint REFERENCES users(id),
  approval_request_id  bigint REFERENCES approval_requests(id),
  changed_at           timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT moves_have_reason CHECK (change_kind NOT IN ('priority_request','admin_move','start_out_of_turn','held','released') OR reason IS NOT NULL)
);
CREATE INDEX ix_queue_changes_order ON queue_changes(order_id, changed_at);

-- FR-PRD-01/02. One job per Make line. Snapshots are what the job sheet printed.
-- A job is frozen while its order is on hold (orders.is_on_hold).
CREATE TABLE jobs (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  job_no            text   NOT NULL UNIQUE,          -- 1015
  job_date          date   NOT NULL,
  order_id          bigint NOT NULL,
  order_line_id     bigint NOT NULL,
  stage_id          bigint NOT NULL REFERENCES production_stages(id),
  stage_entered_at  timestamptz NOT NULL DEFAULT now(),
  is_cancelled      boolean NOT NULL DEFAULT false,
  target_date       date,
  started_at        timestamptz,
  ready_at          timestamptz,
  spec_snapshot     jsonb,
  sizes_snapshot    jsonb,
  print_revision    int    NOT NULL DEFAULT 0,
  reprint_needed    boolean NOT NULL DEFAULT false,  -- FR-AMD-01
  last_printed_at   timestamptz,
  made_qty_note     text,                            -- when cancelled mid-way (FR-CAN-01)
  created_at        timestamptz NOT NULL DEFAULT now(),
  created_by        bigint NOT NULL REFERENCES users(id),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  updated_by        bigint REFERENCES users(id),
  version           int NOT NULL DEFAULT 1,
  FOREIGN KEY (order_line_id, order_id) REFERENCES order_lines(id, order_id)
);
CREATE UNIQUE INDEX ux_jobs_live_line ON jobs(order_line_id) WHERE NOT is_cancelled;
CREATE INDEX ix_jobs_order ON jobs(order_id);
CREATE INDEX ix_jobs_stage ON jobs(stage_id) WHERE NOT is_cancelled;
CREATE INDEX ix_jobs_target ON jobs(target_date) WHERE NOT is_cancelled AND ready_at IS NULL;

-- FR-PRD-09. Part of a job ready, per size.
CREATE TABLE job_ready_sizes (
  job_id     bigint NOT NULL REFERENCES jobs(id) ON DELETE CASCADE,
  size_code  text   NOT NULL REFERENCES sizes(code),
  qty        numeric(12,2) NOT NULL CHECK (qty > 0),
  PRIMARY KEY (job_id, size_code)
);

-- FR-PRD-05/07. Stage moves with time and user; back moves need a reason.
CREATE TABLE job_stage_history (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  job_id         bigint NOT NULL REFERENCES jobs(id),
  from_stage_id  bigint REFERENCES production_stages(id),
  to_stage_id    bigint NOT NULL REFERENCES production_stages(id),
  direction      text   NOT NULL CHECK (direction IN ('start','forward','back')),
  reason         text,
  moved_by       bigint NOT NULL REFERENCES users(id),
  moved_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT back_needs_reason CHECK (direction <> 'back' OR reason IS NOT NULL)
);
CREATE INDEX ix_job_stage_history ON job_stage_history(job_id, moved_at);

-- =====================================================================
-- 9. Dispatch: consignments (GR), invoices, shipments, cartons, payments
--    (FR-DSP-01..12, FR-TRK-01..08, FR-PAY-01..07)
-- =====================================================================

-- Go-live and BOQ imports keep their check report (PRD section 9).
CREATE TABLE import_runs (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  import_kind  text NOT NULL CHECK (import_kind IN
                 ('customers','plants','contacts','addresses','leads','sample_sheets','quotations',
                  'rate_contracts','orders','shipments','invoices','receipts','outstanding','boq')),
  file_id      bigint NOT NULL REFERENCES files(id),
  status       text NOT NULL CHECK (status IN ('checked','imported','failed','discarded')),
  report       jsonb NOT NULL DEFAULT '{}'::jsonb,   -- rows read, rows with problems, problem list
  created_by   bigint NOT NULL REFERENCES users(id),
  created_at   timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE customers ADD CONSTRAINT fk_customers_import FOREIGN KEY (import_run_id) REFERENCES import_runs(id);
ALTER TABLE leads     ADD CONSTRAINT fk_leads_import     FOREIGN KEY (import_run_id) REFERENCES import_runs(id);
ALTER TABLE orders    ADD CONSTRAINT fk_orders_import    FOREIGN KEY (import_run_id) REFERENCES import_runs(id);

-- One GR. Carries one or more shipments to the same consignee (checked in
-- section 11). Tracking is per GR. A consignment imported at go-live may have
-- no shipments (its order was already fully dispatched): customer_id and
-- legacy_invoice_text then say what it is.
CREATE TABLE consignments (
  id                       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  transporter_id           bigint NOT NULL REFERENCES transporters(id),
  gr_no                    text   NOT NULL,
  gr_date                  date   NOT NULL,
  station                  text   NOT NULL,
  freight                  text   NOT NULL CHECK (freight IN ('paid','to_pay')),
  cc_attach                boolean NOT NULL DEFAULT false,      -- Q-07
  door_delivery            boolean NOT NULL DEFAULT false,
  transporter_note         text,                                -- 'Material Deliver Without Appointment'
  delivery_address_id      bigint REFERENCES addresses(id),     -- one consignee per GR
  customer_id              bigint REFERENCES customers(id),
  consignee_snapshot       jsonb  NOT NULL,
  legacy_invoice_text      text,                                -- go-live import only
  gr_file_id               bigint REFERENCES files(id),
  original_expected_date   date   NOT NULL,                     -- first promise is kept (FR-TRK-04)
  expected_date            date   NOT NULL,
  tracking_status          text   NOT NULL DEFAULT 'in_transit' CHECK (tracking_status IN
                             ('in_transit','out_for_delivery','delivered','undelivered','returned','lost')),
  last_event_at            timestamptz,
  last_checked_at          timestamptz,                         -- FR-TRK-07
  last_check_error         text,
  delivered_on             date,
  received_by              text,
  pod_file_id              bigint REFERENCES files(id),
  exception_note           text,                                -- FR-TRK-08
  manual_status_hold       boolean NOT NULL DEFAULT false,      -- a hand-set status is not overwritten by the API (R-20)
  delivered_short          boolean NOT NULL DEFAULT false,      -- fewer cartons arrived (R-21); open until a note closes it
  short_closed_note        text,
  import_run_id            bigint REFERENCES import_runs(id),
  created_at               timestamptz NOT NULL DEFAULT now(),
  created_by               bigint NOT NULL REFERENCES users(id),
  updated_at               timestamptz NOT NULL DEFAULT now(),
  updated_by               bigint REFERENCES users(id),
  version                  int NOT NULL DEFAULT 1,
  CONSTRAINT delivered_fields CHECK (tracking_status <> 'delivered' OR (delivered_on IS NOT NULL AND received_by IS NOT NULL)),
  CONSTRAINT exception_note_needed CHECK (tracking_status NOT IN ('undelivered','returned','lost') OR exception_note IS NOT NULL),
  CONSTRAINT expected_after_gr CHECK (original_expected_date >= gr_date AND expected_date >= gr_date)
);
-- GR numbers compared without spaces and case (SC-DSP-17)
CREATE UNIQUE INDEX ux_consignments_gr ON consignments(transporter_id, upper(regexp_replace(gr_no, '\s', '', 'g')));
CREATE INDEX ix_consignments_overdue ON consignments(expected_date) WHERE tracking_status IN ('in_transit','out_for_delivery','undelivered');
CREATE INDEX ix_consignments_gr_trgm ON consignments USING gin (gr_no gin_trgm_ops);

CREATE TABLE tracking_events (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  consignment_id  bigint NOT NULL REFERENCES consignments(id),
  event_at        timestamptz NOT NULL,
  status          text   NOT NULL,
  place           text,
  source          text   NOT NULL CHECK (source IN ('api','website','manual','customer')),  -- customer = told by the customer (R-12)
  raw             jsonb,                        -- API response row, for support
  created_by      bigint REFERENCES users(id),  -- NULL for API
  created_at      timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT manual_has_user CHECK (source = 'api' OR created_by IS NOT NULL)
);
CREATE UNIQUE INDEX ux_tracking_event_dedupe ON tracking_events(consignment_id, event_at, status);

-- FR-TRK-04. Follow-ups with the transporter.
CREATE TABLE tracking_followups (
  id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  consignment_id     bigint NOT NULL REFERENCES consignments(id),
  via                text   NOT NULL CHECK (via IN ('call','email','website','visit')),
  spoke_to           text,
  what_said          text   NOT NULL,
  new_expected_date  date,
  created_at         timestamptz NOT NULL DEFAULT now(),
  created_by         bigint NOT NULL REFERENCES users(id)
);
CREATE INDEX ix_tracking_followups ON tracking_followups(consignment_id);

-- FR-PAY-01. Read from Busy (API or Excel) or entered by hand. Paid / part paid
-- is worked out in v_invoice_ageing, so it can never go stale. When Busy only
-- gives an outstanding figure (Excel report), busy_outstanding is used.
CREATE TABLE invoices (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  invoice_no        citext NOT NULL UNIQUE,          -- SSH/26-27/2400
  invoice_date      date   NOT NULL,
  invoice_time      time,
  customer_id       bigint REFERENCES customers(id), -- NULL until matched (FR-BUSY-01)
  busy_ref          text,
  bill_to_text      text,
  ship_to_text      text,
  order_no_text     text,                            -- 'By Mail'
  order_date        date,
  taxable_value     numeric(14,2) NOT NULL DEFAULT 0,
  freight_amount    numeric(14,2) NOT NULL DEFAULT 0,
  cgst              numeric(14,2) NOT NULL DEFAULT 0,
  sgst              numeric(14,2) NOT NULL DEFAULT 0,
  igst              numeric(14,2) NOT NULL DEFAULT 0,
  grand_total       numeric(14,2) NOT NULL CHECK (grand_total >= 0),
  transport_text    text,
  station_text      text,
  gr_no_text        text,
  gr_date           date,
  irn               text,
  credit_days       int  NOT NULL DEFAULT 45,        -- copied from the order when linked (section 11)
  due_date          date GENERATED ALWAYS AS (invoice_date + credit_days) STORED,   -- FR-PAY-03
  flag45_date       date GENERATED ALWAYS AS (invoice_date + 45) STORED,            -- fixed 45-day flag
  received_total    numeric(14,2) NOT NULL DEFAULT 0,
  deduction_total   numeric(14,2) NOT NULL DEFAULT 0,
  busy_outstanding  numeric(14,2),                  -- from the latest outstanding report (R-15)
  outstanding_as_of date,                           -- date of that report; missing from a later report = 0
  balance           numeric(14,2) GENERATED ALWAYS AS
                      (coalesce(busy_outstanding, grand_total - received_total - deduction_total)) STORED,
  is_cancelled      boolean NOT NULL DEFAULT false,
  source            text NOT NULL CHECK (source IN ('busy_api','busy_excel','manual')),
  import_run_id     bigint REFERENCES import_runs(id),
  last_synced_at    timestamptz,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  version           int NOT NULL DEFAULT 1
);
CREATE INDEX ix_invoices_customer ON invoices(customer_id);
CREATE INDEX ix_invoices_open ON invoices(due_date) WHERE NOT is_cancelled AND balance > 0;
CREATE INDEX ix_invoices_unmatched ON invoices(id) WHERE customer_id IS NULL;
CREATE INDEX ix_invoices_no_trgm ON invoices USING gin ((invoice_no::text) gin_trgm_ops);

CREATE TABLE invoice_lines (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  invoice_id     bigint NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
  line_no        int    NOT NULL,
  description    text   NOT NULL,
  hsn            text,
  qty            numeric(12,2) NOT NULL,
  unit           text,
  rate           numeric(14,2),
  amount         numeric(14,2),
  order_line_id  bigint REFERENCES order_lines(id),   -- matched for FR-DSP-12
  UNIQUE (invoice_id, line_no)
);

-- FR-DSP-02..12, FR-TRK-08. One shipment = one invoice for one order site (Q-15).
-- A returned shipment keeps its record; its quantity goes back to the balance
-- and is sent again as a new shipment pointing to it (resend_of_id).
CREATE TABLE shipments (
  id                     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id               bigint NOT NULL REFERENCES orders(id),
  order_site_id          bigint NOT NULL,
  consignment_id         bigint REFERENCES consignments(id),
  invoice_id             bigint REFERENCES invoices(id),
  status                 text   NOT NULL DEFAULT 'packing' CHECK (status IN ('packing','packed','dispatched','returned','lost','cancelled')),
  consignee_snapshot     jsonb  NOT NULL,
  bill_to_snapshot       jsonb  NOT NULL DEFAULT '{}'::jsonb,
  attention_name         text,                         -- envelope Kind Attention
  shipment_notes         text,                         -- 'Material in 1 Carton'
  additional_notes       text,
  is_part_dispatch       boolean NOT NULL DEFAULT false,
  allow_over_dispatch    boolean NOT NULL DEFAULT false, -- only with an approved request (FR-CAN-03)
  approval_request_id    bigint REFERENCES approval_requests(id),
  resend_of_id           bigint REFERENCES shipments(id),
  busy_push_status       text   NOT NULL DEFAULT 'not_sent' CHECK (busy_push_status IN ('not_sent','sent','failed','typed_in_busy')),
  busy_push_error        text,
  invoice_check          text   NOT NULL DEFAULT 'not_checked' CHECK (invoice_check IN ('not_checked','match','mismatch','mismatch_accepted')),
  packed_at              timestamptz,
  packed_by              bigint REFERENCES users(id),
  dispatched_at          timestamptz,
  dispatched_by          bigint REFERENCES users(id),
  returned_at            timestamptz,                  -- also used for Lost
  return_note            text,
  cancelled_at           timestamptz,
  cancel_reason          text,
  label_photo_file_id    bigint REFERENCES files(id),
  created_at             timestamptz NOT NULL DEFAULT now(),
  created_by             bigint NOT NULL REFERENCES users(id),
  updated_at             timestamptz NOT NULL DEFAULT now(),
  updated_by             bigint REFERENCES users(id),
  version                int NOT NULL DEFAULT 1,
  FOREIGN KEY (order_site_id, order_id) REFERENCES order_sites(id, order_id),
  -- FR-DSP-06: Dispatched needs an invoice and a GR.
  CONSTRAINT dispatched_complete CHECK (status NOT IN ('dispatched','returned','lost') OR (invoice_id IS NOT NULL AND consignment_id IS NOT NULL AND dispatched_at IS NOT NULL)),
  CONSTRAINT packed_has_time     CHECK (status IN ('packing','cancelled') OR packed_at IS NOT NULL),
  CONSTRAINT returned_has_note   CHECK (status NOT IN ('returned','lost') OR (returned_at IS NOT NULL AND return_note IS NOT NULL)),
  CONSTRAINT cancel_has_reason   CHECK (status <> 'cancelled' OR (cancelled_at IS NOT NULL AND cancel_reason IS NOT NULL)),
  CONSTRAINT part_needs_approval CHECK (NOT (is_part_dispatch OR allow_over_dispatch) OR approval_request_id IS NOT NULL),
  CONSTRAINT not_resend_of_self  CHECK (resend_of_id IS NULL OR resend_of_id <> id)
);
-- One live shipment per invoice; a returned shipment's invoice can be re-sent.
CREATE UNIQUE INDEX ux_shipments_invoice ON shipments(invoice_id) WHERE status NOT IN ('cancelled','returned','lost');
CREATE INDEX ix_shipments_order ON shipments(order_id);
CREATE INDEX ix_shipments_site ON shipments(order_site_id);
CREATE INDEX ix_shipments_consignment ON shipments(consignment_id);

ALTER TABLE activities ADD CONSTRAINT fk_activities_shipment FOREIGN KEY (shipment_id) REFERENCES shipments(id);
ALTER TABLE activities ADD CONSTRAINT fk_activities_invoice  FOREIGN KEY (invoice_id)  REFERENCES invoices(id);
CREATE INDEX ix_activities_shipment ON activities(shipment_id) WHERE shipment_id IS NOT NULL;
CREATE INDEX ix_activities_invoice  ON activities(invoice_id)  WHERE invoice_id IS NOT NULL;

CREATE TABLE cartons (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  shipment_id  bigint NOT NULL REFERENCES shipments(id) ON DELETE CASCADE,
  carton_no    int    NOT NULL CHECK (carton_no > 0),
  weight_kg    numeric(8,2) CHECK (weight_kg > 0),
  description  text,                                   -- 'XXL – 100 Pcs.'
  UNIQUE (shipment_id, carton_no)
);

CREATE TABLE carton_items (
  carton_id      bigint NOT NULL REFERENCES cartons(id) ON DELETE CASCADE,
  order_line_id  bigint NOT NULL REFERENCES order_lines(id),
  size_code      text   NOT NULL REFERENCES sizes(code),
  qty            numeric(12,2) NOT NULL CHECK (qty > 0),
  PRIMARY KEY (carton_id, order_line_id, size_code)
);
CREATE INDEX ix_carton_items_line ON carton_items(order_line_id, size_code);

-- FR-PAY-02, FR-PAY-06. Receipts and how they are split over invoices.
CREATE TABLE receipts (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  customer_id    bigint NOT NULL REFERENCES customers(id),
  receipt_date   date   NOT NULL,
  amount         numeric(14,2) NOT NULL CHECK (amount > 0),
  mode           text,
  reference      text,
  busy_ref       text UNIQUE,
  source         text NOT NULL CHECK (source IN ('busy_api','busy_excel','manual')),
  import_run_id  bigint REFERENCES import_runs(id),
  created_at     timestamptz NOT NULL DEFAULT now(),
  created_by     bigint REFERENCES users(id)
);
CREATE TABLE receipt_allocations (
  receipt_id  bigint NOT NULL REFERENCES receipts(id) ON DELETE CASCADE,
  invoice_id  bigint NOT NULL REFERENCES invoices(id),
  amount      numeric(14,2) NOT NULL CHECK (amount > 0),
  PRIMARY KEY (receipt_id, invoice_id)
);
CREATE INDEX ix_receipt_alloc_invoice ON receipt_allocations(invoice_id);

CREATE TABLE invoice_deductions (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  invoice_id      bigint NOT NULL REFERENCES invoices(id),
  deduction_type  text   NOT NULL CHECK (deduction_type IN ('tds','ld','shortage','damage','credit_note','other')),
  reference       text,                            -- credit note no. (R-19)
  amount          numeric(14,2) NOT NULL CHECK (amount > 0),
  deduction_date  date,
  note            text,
  source          text NOT NULL CHECK (source IN ('busy_api','busy_excel','manual')),
  created_at      timestamptz NOT NULL DEFAULT now(),
  created_by      bigint REFERENCES users(id)
);
CREATE INDEX ix_deductions_invoice ON invoice_deductions(invoice_id);

-- =====================================================================
-- 10. Documents, prints, notifications, background runs, audit
-- =====================================================================

-- FR-DOC-01. Attached to exactly one record.
CREATE TABLE documents (
  id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  file_id         bigint NOT NULL REFERENCES files(id),
  doc_type_id     bigint NOT NULL REFERENCES list_values(id),
  doc_date        date,
  note            text,
  customer_id     bigint REFERENCES customers(id),
  lead_id         bigint REFERENCES leads(id),
  order_id        bigint REFERENCES orders(id),
  shipment_id     bigint REFERENCES shipments(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  created_by      bigint NOT NULL REFERENCES users(id),
  deleted_at      timestamptz,
  CONSTRAINT document_one_owner CHECK (num_nonnulls(customer_id, lead_id, order_id, shipment_id) = 1)
);
CREATE INDEX ix_documents_customer ON documents(customer_id) WHERE customer_id IS NOT NULL;
CREATE INDEX ix_documents_lead     ON documents(lead_id)     WHERE lead_id IS NOT NULL;
CREATE INDEX ix_documents_order    ON documents(order_id)    WHERE order_id IS NOT NULL;
CREATE INDEX ix_documents_shipment ON documents(shipment_id) WHERE shipment_id IS NOT NULL;

-- FR-SYS-03, FR-DSP-09. Every print, with a PDF copy.
CREATE TABLE print_log (
  id             bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  print_kind     text   NOT NULL CHECK (print_kind IN
                   ('sample_sheet','tds','quotation','job_sheet','queue_sheet','packing_list',
                    'forwarding_note','parcel_labels','envelope')),
  source_table   text   NOT NULL,
  source_id      bigint NOT NULL,
  revision_text  text,
  is_draft       boolean NOT NULL DEFAULT false,      -- DRAFT packing list (FR-DSP-06)
  is_copy        boolean NOT NULL DEFAULT false,      -- reprint of the same revision marked COPY (R-22)
  superseded     boolean NOT NULL DEFAULT false,      -- e.g. packing list of a cancelled invoice
  copies         int    NOT NULL DEFAULT 1 CHECK (copies > 0),
  pdf_file_id    bigint REFERENCES files(id),
  printed_by     bigint NOT NULL REFERENCES users(id),
  printed_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ix_print_log_source ON print_log(source_table, source_id);

-- PRD 5.15. dedupe_key stops the 9:00 run from repeating a notice.
CREATE TABLE notifications (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id       bigint NOT NULL REFERENCES users(id),
  event_type    text   NOT NULL,
  title         text   NOT NULL,
  body          text,
  link_table    text,
  link_id       bigint,
  dedupe_key    text   NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  read_at       timestamptz,
  UNIQUE (user_id, dedupe_key)
);
CREATE INDEX ix_notifications_unread ON notifications(user_id, created_at DESC) WHERE read_at IS NULL;

-- FR-BUSY-02, NFR-05, FR-TRK-07. Every background run: Busy sync or Excel import,
-- nightly backup and restore test, tracking API check, 9:00 notifications.
CREATE TABLE job_runs (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind             text NOT NULL CHECK (kind IN
                     ('busy_customers','busy_invoices','busy_receipts','busy_shipment_push','busy_customer_push',
                      'backup','restore_test','tracking_check','notifications')),
  source           text CHECK (source IN ('api','excel','scheduler','manual')),
  file_id          bigint REFERENCES files(id),
  started_at       timestamptz NOT NULL DEFAULT now(),
  finished_at      timestamptz,
  status           text NOT NULL DEFAULT 'running' CHECK (status IN ('running','ok','partial','failed')),
  records_read     int NOT NULL DEFAULT 0,
  records_written  int NOT NULL DEFAULT 0,
  detail           jsonb NOT NULL DEFAULT '{}'::jsonb,   -- errors, backup path and size
  started_by       bigint REFERENCES users(id),
  CONSTRAINT finished_status CHECK ((status = 'running') = (finished_at IS NULL))
);
CREATE INDEX ix_job_runs_kind ON job_runs(kind, started_at DESC);

-- FR-ACC-02, NFR-07. Append-only. record_key is text so composite-key tables
-- can be audited too. Only changed fields are kept for updates.
CREATE TABLE audit_log (
  id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at           timestamptz NOT NULL DEFAULT now(),
  user_id      bigint,
  action       text NOT NULL CHECK (action IN ('insert','update','delete','login','logout','login_failed','print','export','approve','reject')),
  table_name   text NOT NULL,
  record_key   text,
  old_values   jsonb,
  new_values   jsonb,
  ip_address   inet
);
CREATE INDEX ix_audit_record ON audit_log(table_name, record_key, at);
CREATE INDEX ix_audit_user   ON audit_log(user_id, at);

CREATE FUNCTION audit_log_is_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'audit_log is append-only';
END $$;
CREATE TRIGGER trg_audit_no_change BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW EXECUTE FUNCTION audit_log_is_append_only();
CREATE TRIGGER trg_audit_no_truncate BEFORE TRUNCATE ON audit_log
  FOR EACH STATEMENT EXECUTE FUNCTION audit_log_is_append_only();

-- Generic row audit. Trigger arguments = key columns (default 'id').
-- The app sets the user per transaction:  SET LOCAL app.user_id = '7';
-- Secrets are never copied into the log; updates that change nothing are skipped.
CREATE FUNCTION audit_row() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  uid      bigint := nullif(current_setting('app.user_id', true), '')::bigint;
  o        jsonb;
  n        jsonb;
  k        text := '';
  i        int;
  src      jsonb;
  secret   text[] := ARRAY['password_hash','failed_logins','locked_until','last_login_at','updated_at','version'];
BEGIN
  IF TG_OP <> 'INSERT' THEN o := to_jsonb(OLD) - secret; END IF;
  IF TG_OP <> 'DELETE' THEN n := to_jsonb(NEW) - secret; END IF;
  IF TG_OP = 'UPDATE' THEN
    IF o = n THEN RETURN NEW; END IF;
    -- keep only the fields that changed
    SELECT jsonb_object_agg(key, value) INTO o FROM jsonb_each(o) WHERE n -> key IS DISTINCT FROM value;
    SELECT jsonb_object_agg(key, value) INTO n FROM jsonb_each(to_jsonb(NEW) - secret) WHERE o ? key;
  END IF;

  src := CASE WHEN TG_OP = 'DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END;
  IF TG_NARGS = 0 THEN
    k := src ->> 'id';
  ELSE
    FOR i IN 0 .. TG_NARGS - 1 LOOP
      k := k || CASE WHEN i > 0 THEN '/' ELSE '' END || coalesce(src ->> TG_ARGV[i], '');
    END LOOP;
  END IF;

  INSERT INTO audit_log(user_id, action, table_name, record_key, old_values, new_values)
  VALUES (uid, lower(TG_OP), TG_TABLE_NAME, k, o, n);
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;

-- =====================================================================
-- 11. Integrity rules that span tables (BR-01, FR-DSP-03, FR-AMD-01)
-- =====================================================================

-- Line rules, checked at commit so a form can save all its rows together:
--   (a) line qty = sum of its sizes
--   (b) line qty = sum of its site quantities
--   (c) a site's optional size split adds up to the site quantity
--   (d) per size, the site splits never exceed the line's size quantity
CREATE FUNCTION check_order_line(p_line bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_qty   numeric;
  v_sum   numeric;
  v_bad   text;
BEGIN
  SELECT qty INTO v_qty FROM order_lines WHERE id = p_line FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;

  SELECT coalesce(sum(qty), 0) INTO v_sum FROM order_line_sizes WHERE order_line_id = p_line;
  -- Sizes to follow (R-14): a size split, when given, may not exceed the quantity.
  IF (SELECT sizes_pending FROM order_lines WHERE id = p_line) THEN
    IF v_sum > v_qty THEN
      RAISE EXCEPTION 'Order line %: sizes so far % are more than the quantity %', p_line, v_sum, v_qty;
    END IF;
  ELSIF v_sum <> v_qty THEN
    RAISE EXCEPTION 'Order line %: quantity % does not match the size total %', p_line, v_qty, v_sum;
  END IF;

  SELECT coalesce(sum(qty), 0) INTO v_sum FROM order_site_allocations WHERE order_line_id = p_line;
  IF v_sum <> v_qty THEN
    RAISE EXCEPTION 'Order line %: site quantities add up to %, not %', p_line, v_sum, v_qty;
  END IF;

  SELECT string_agg(a.order_site_id::text, ', ') INTO v_bad
    FROM order_site_allocations a
    JOIN (SELECT order_site_id, sum(qty) q FROM order_site_allocation_sizes
           WHERE order_line_id = p_line GROUP BY order_site_id) s USING (order_site_id)
   WHERE a.order_line_id = p_line AND s.q <> a.qty;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Order line %: size split does not add up for site(s) %', p_line, v_bad;
  END IF;

  SELECT string_agg(z.size_code, ', ') INTO v_bad
    FROM (SELECT size_code, sum(qty) q FROM order_site_allocation_sizes
           WHERE order_line_id = p_line GROUP BY size_code) z
    LEFT JOIN order_line_sizes ls ON ls.order_line_id = p_line AND ls.size_code = z.size_code
   WHERE z.q > coalesce(ls.qty, 0);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Order line %: site size splits exceed the ordered quantity for size(s) %', p_line, v_bad;
  END IF;
END $$;

CREATE FUNCTION trg_check_order_line() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_TABLE_NAME = 'order_lines' THEN
    PERFORM check_order_line(NEW.id);
  ELSIF TG_OP = 'DELETE' THEN
    PERFORM check_order_line(OLD.order_line_id);
  ELSE
    PERFORM check_order_line(NEW.order_line_id);
  END IF;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER trg_line_rules_lines AFTER INSERT OR UPDATE OF qty, sizes_pending ON order_lines
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_order_line();
CREATE CONSTRAINT TRIGGER trg_line_rules_sizes AFTER INSERT OR UPDATE OR DELETE ON order_line_sizes
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_order_line();
CREATE CONSTRAINT TRIGGER trg_line_rules_alloc AFTER INSERT OR UPDATE OR DELETE ON order_site_allocations
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_order_line();
CREATE CONSTRAINT TRIGGER trg_line_rules_alloc_sizes AFTER INSERT OR UPDATE OR DELETE ON order_site_allocation_sizes
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_order_line();

-- Packed quantity rules for one site and line (FR-DSP-03, FR-AMD-01, FR-CAN-03):
--   packed in live shipments + shipped before go-live
--     <= site quantity - short-closed - cancelled (+ approved extra)
--   and per size, packed across all sites <= ordered size quantity (+ approved extra).
-- Live = not cancelled, returned or lost (their quantity is back in the balance).
CREATE FUNCTION check_site_line(p_site bigint, p_line bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_alloc   order_site_allocations%ROWTYPE;
  v_packed  numeric;
  v_extra   numeric;
  v_bad     text;
BEGIN
  PERFORM 1 FROM order_sites WHERE id = p_site FOR UPDATE;   -- serialise packers of one site
  SELECT * INTO v_alloc FROM order_site_allocations WHERE order_site_id = p_site AND order_line_id = p_line;

  SELECT coalesce(sum((r.payload ->> 'extra_qty')::numeric), 0) INTO v_extra
    FROM shipments s JOIN approval_requests r ON r.id = s.approval_request_id
   WHERE s.order_site_id = p_site AND s.allow_over_dispatch AND s.status NOT IN ('cancelled','returned','lost')
     AND r.status = 'approved' AND r.request_type = 'over_dispatch';

  SELECT coalesce(sum(ci.qty), 0) INTO v_packed
    FROM carton_items ci JOIN cartons c ON c.id = ci.carton_id JOIN shipments s ON s.id = c.shipment_id
   WHERE s.order_site_id = p_site AND s.status NOT IN ('cancelled','returned','lost') AND ci.order_line_id = p_line;

  IF v_alloc.order_line_id IS NULL THEN
    IF v_packed > 0 THEN
      RAISE EXCEPTION 'Line % is not ordered for this delivery site', p_line;
    END IF;
    RETURN;
  END IF;

  IF v_packed + v_alloc.opening_shipped_qty
     > v_alloc.qty - v_alloc.short_closed_qty - v_alloc.cancelled_qty + v_extra THEN
    RAISE EXCEPTION 'Line % at site %: % packed or shipped, only % open for this site',
      p_line, p_site, v_packed + v_alloc.opening_shipped_qty,
      v_alloc.qty - v_alloc.short_closed_qty - v_alloc.cancelled_qty + v_extra;
  END IF;

  SELECT string_agg(p.size_code, ', ') INTO v_bad
    FROM (SELECT ci.size_code, sum(ci.qty) q
            FROM carton_items ci JOIN cartons c ON c.id = ci.carton_id JOIN shipments s ON s.id = c.shipment_id
           WHERE s.status NOT IN ('cancelled','returned','lost') AND ci.order_line_id = p_line
           GROUP BY ci.size_code) p
    LEFT JOIN order_line_sizes ls ON ls.order_line_id = p_line AND ls.size_code = p.size_code
   WHERE p.q > coalesce(ls.qty, 0) + v_extra;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'Line %: more packed than ordered for size(s) %', p_line, v_bad;
  END IF;
END $$;

CREATE FUNCTION trg_check_carton_item() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_site   bigint;
  v_order  bigint;
BEGIN
  SELECT s.order_site_id, s.order_id INTO v_site, v_order
    FROM cartons c JOIN shipments s ON s.id = c.shipment_id WHERE c.id = NEW.carton_id;
  IF NOT EXISTS (SELECT 1 FROM order_lines WHERE id = NEW.order_line_id AND order_id = v_order) THEN
    RAISE EXCEPTION 'Line % does not belong to order %', NEW.order_line_id, v_order;
  END IF;
  PERFORM check_site_line(v_site, NEW.order_line_id);
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER trg_carton_item_rules AFTER INSERT OR UPDATE ON carton_items
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_carton_item();

-- An amendment or short close may not take a site below what is already packed.
CREATE FUNCTION trg_check_alloc_vs_packed() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    PERFORM check_site_line(OLD.order_site_id, OLD.order_line_id);
  ELSE
    PERFORM check_site_line(NEW.order_site_id, NEW.order_line_id);
  END IF;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER trg_alloc_vs_packed AFTER UPDATE OR DELETE ON order_site_allocations
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_alloc_vs_packed();

-- Re-check when a shipment comes back to life (e.g. returned -> dispatched by mistake fixed).
CREATE FUNCTION trg_check_shipment_qty() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r record;
BEGIN
  FOR r IN SELECT DISTINCT ci.order_line_id FROM cartons c JOIN carton_items ci ON ci.carton_id = c.id
            WHERE c.shipment_id = NEW.id LOOP
    PERFORM check_site_line(NEW.order_site_id, r.order_line_id);
  END LOOP;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER trg_shipment_qty AFTER UPDATE OF status, allow_over_dispatch ON shipments
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_shipment_qty();

-- Shipment rules: one consignee per GR, invoice of the same customer,
-- approvals really approved; copies the order's credit days to its invoice.
CREATE FUNCTION trg_check_shipment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_customer   bigint;
  v_credit     int;
  v_site_addr  bigint;
  v_gr_addr    bigint;
  v_inv_cust   bigint;
  v_req        approval_requests%ROWTYPE;
BEGIN
  SELECT customer_id, credit_days INTO v_customer, v_credit FROM orders WHERE id = NEW.order_id;

  -- R-16: an order on hold cannot be packed or dispatched.
  IF NEW.status IN ('packed','dispatched') AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM NEW.status)
     AND EXISTS (SELECT 1 FROM orders WHERE id = NEW.order_id AND is_on_hold) THEN
    RAISE EXCEPTION 'This order is on hold and cannot be packed or dispatched';
  END IF;
  SELECT delivery_address_id INTO v_site_addr FROM order_sites WHERE id = NEW.order_site_id;

  IF NEW.consignment_id IS NOT NULL THEN
    SELECT delivery_address_id INTO v_gr_addr FROM consignments WHERE id = NEW.consignment_id;
    IF v_gr_addr IS NULL THEN
      UPDATE consignments SET delivery_address_id = v_site_addr, customer_id = v_customer WHERE id = NEW.consignment_id;
    ELSIF v_gr_addr <> v_site_addr THEN
      RAISE EXCEPTION 'GR % already goes to a different consignee', NEW.consignment_id;
    END IF;
  END IF;

  IF NEW.invoice_id IS NOT NULL THEN
    SELECT customer_id INTO v_inv_cust FROM invoices WHERE id = NEW.invoice_id;
    IF v_inv_cust IS NOT NULL AND v_inv_cust <> v_customer THEN
      RAISE EXCEPTION 'Invoice % belongs to another customer', NEW.invoice_id;
    END IF;
    IF TG_OP = 'INSERT' OR OLD.invoice_id IS DISTINCT FROM NEW.invoice_id THEN
      UPDATE invoices SET credit_days = v_credit, customer_id = coalesce(customer_id, v_customer)
       WHERE id = NEW.invoice_id;
    END IF;
  END IF;

  IF NEW.approval_request_id IS NOT NULL AND (NEW.is_part_dispatch OR NEW.allow_over_dispatch) THEN
    SELECT * INTO v_req FROM approval_requests WHERE id = NEW.approval_request_id;
    IF v_req.status <> 'approved' OR v_req.order_id <> NEW.order_id
       OR v_req.request_type NOT IN ('part_dispatch','over_dispatch') THEN
      RAISE EXCEPTION 'Shipment needs an approved part-dispatch or over-dispatch request for this order';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_shipment_rules BEFORE INSERT OR UPDATE ON shipments
  FOR EACH ROW EXECUTE FUNCTION trg_check_shipment();

-- Packing and dispatch are separate steps. Packing (address, envelope name,
-- notes, cartons) can be corrected while the shipment is 'packing' or 'packed';
-- once it is dispatched it is locked. A dispatched shipment never goes back.
CREATE FUNCTION trg_lock_shipment_after_dispatch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status IN ('dispatched','returned','lost') THEN
    IF NEW.status IN ('packing','packed') THEN
      RAISE EXCEPTION 'Shipment % is already dispatched and cannot go back to packing', OLD.id;
    END IF;
    IF (NEW.order_id, NEW.order_site_id, NEW.consignee_snapshot, NEW.bill_to_snapshot, NEW.attention_name, NEW.shipment_notes, NEW.additional_notes, NEW.packed_at, NEW.packed_by)
       IS DISTINCT FROM
       (OLD.order_id, OLD.order_site_id, OLD.consignee_snapshot, OLD.bill_to_snapshot, OLD.attention_name, OLD.shipment_notes, OLD.additional_notes, OLD.packed_at, OLD.packed_by) THEN
      RAISE EXCEPTION 'Shipment % is already dispatched; its packing details cannot be changed', OLD.id;
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_shipment_lock BEFORE UPDATE ON shipments
  FOR EACH ROW EXECUTE FUNCTION trg_lock_shipment_after_dispatch();

CREATE FUNCTION trg_lock_cartons_after_dispatch() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_ship    bigint;
  v_status  text;
BEGIN
  IF TG_TABLE_NAME = 'cartons' THEN
    v_ship := CASE WHEN TG_OP = 'DELETE' THEN OLD.shipment_id ELSE NEW.shipment_id END;
  ELSE
    SELECT shipment_id INTO v_ship FROM cartons
     WHERE id = CASE WHEN TG_OP = 'DELETE' THEN OLD.carton_id ELSE NEW.carton_id END;
  END IF;
  SELECT status INTO v_status FROM shipments WHERE id = v_ship;
  IF v_status IS NOT NULL AND v_status NOT IN ('packing','packed') THEN
    RAISE EXCEPTION 'Shipment % is already dispatched; its cartons cannot be changed', v_ship;
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER trg_cartons_lock BEFORE INSERT OR UPDATE OR DELETE ON cartons
  FOR EACH ROW EXECUTE FUNCTION trg_lock_cartons_after_dispatch();
CREATE TRIGGER trg_carton_items_lock BEFORE INSERT OR UPDATE OR DELETE ON carton_items
  FOR EACH ROW EXECUTE FUNCTION trg_lock_cartons_after_dispatch();

-- A job belongs to a Make line; a buy-in row to a Buy-in line.
CREATE FUNCTION trg_check_line_supply() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_supply text;
BEGIN
  SELECT supply INTO v_supply FROM order_lines WHERE id = NEW.order_line_id;
  IF TG_TABLE_NAME = 'jobs' AND v_supply <> 'make' THEN
    RAISE EXCEPTION 'A job can only be made for a Make line';
  ELSIF TG_TABLE_NAME = 'buyin_items' AND v_supply <> 'buy_in' THEN
    RAISE EXCEPTION 'Buy-in tracking is only for Buy-in lines';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_job_supply BEFORE INSERT OR UPDATE OF order_line_id ON jobs
  FOR EACH ROW EXECUTE FUNCTION trg_check_line_supply();
CREATE TRIGGER trg_buyin_supply BEFORE INSERT OR UPDATE OF order_line_id ON buyin_items
  FOR EACH ROW EXECUTE FUNCTION trg_check_line_supply();
-- A line's supply cannot be switched once a job or buy-in row exists.
CREATE FUNCTION trg_lock_line_supply() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  -- R-24: switch through an amendment: cancel the job (or buy-in) first, then change.
  IF NEW.supply <> OLD.supply AND (EXISTS (SELECT 1 FROM jobs WHERE order_line_id = NEW.id AND NOT is_cancelled)
                                   OR EXISTS (SELECT 1 FROM buyin_items WHERE order_line_id = NEW.id AND status <> 'cancelled')) THEN
    RAISE EXCEPTION 'Line % has a live job or buy-in record; cancel it before switching Make/Buy-in', NEW.id;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_line_supply_lock BEFORE UPDATE OF supply ON order_lines
  FOR EACH ROW EXECUTE FUNCTION trg_lock_line_supply();

-- Queue row exists exactly when the order is waiting, not held, not cancelled (BR-03, FR-HOLD-01).
CREATE FUNCTION check_order_queue(p_order bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_should  boolean;
  v_is      boolean;
BEGIN
  SELECT (status = 'waiting' AND NOT is_on_hold) INTO v_should FROM orders WHERE id = p_order;
  IF NOT FOUND THEN RETURN; END IF;
  v_is := EXISTS (SELECT 1 FROM production_queue WHERE order_id = p_order);
  IF v_should AND NOT v_is THEN
    RAISE EXCEPTION 'Order % is Waiting but not in the production queue', p_order;
  ELSIF v_is AND NOT v_should THEN
    RAISE EXCEPTION 'Order % is in the production queue but is not a waiting, active order', p_order;
  END IF;
END $$;
CREATE FUNCTION trg_check_order_queue_orders() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM check_order_queue(NEW.id);
  RETURN NULL;
END $$;
CREATE FUNCTION trg_check_order_queue_queue() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM check_order_queue(OLD.order_id);
  ELSE PERFORM check_order_queue(NEW.order_id); END IF;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER trg_order_queue_orders AFTER INSERT OR UPDATE OF status, is_on_hold ON orders
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_order_queue_orders();
CREATE CONSTRAINT TRIGGER trg_order_queue_queue AFTER INSERT OR DELETE ON production_queue
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_order_queue_queue();

-- Invoice totals (FR-PAY-02).
CREATE FUNCTION refresh_invoice_totals(p_invoice bigint) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.system', 'on', true);
  UPDATE invoices i SET
    received_total  = coalesce((SELECT sum(amount) FROM receipt_allocations WHERE invoice_id = i.id), 0),
    deduction_total = coalesce((SELECT sum(amount) FROM invoice_deductions  WHERE invoice_id = i.id), 0)
  WHERE i.id = p_invoice;
  PERFORM set_config('app.system', '', true);
END $$;
CREATE FUNCTION trg_refresh_invoice() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN PERFORM refresh_invoice_totals(OLD.invoice_id);
  ELSE PERFORM refresh_invoice_totals(NEW.invoice_id); END IF;
  IF TG_OP = 'UPDATE' AND OLD.invoice_id <> NEW.invoice_id THEN
    PERFORM refresh_invoice_totals(OLD.invoice_id);
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER trg_alloc_refresh AFTER INSERT OR UPDATE OR DELETE ON receipt_allocations
  FOR EACH ROW EXECUTE FUNCTION trg_refresh_invoice();
CREATE TRIGGER trg_deduction_refresh AFTER INSERT OR UPDATE OR DELETE ON invoice_deductions
  FOR EACH ROW EXECUTE FUNCTION trg_refresh_invoice();

-- A receipt cannot be split over more than its amount.
CREATE FUNCTION trg_check_receipt_allocation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  PERFORM 1 FROM receipts WHERE id = NEW.receipt_id FOR UPDATE;
  IF (SELECT sum(amount) FROM receipt_allocations WHERE receipt_id = NEW.receipt_id)
     > (SELECT amount FROM receipts WHERE id = NEW.receipt_id) THEN
    RAISE EXCEPTION 'Receipt % is allocated beyond its amount', NEW.receipt_id;
  END IF;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER trg_receipt_alloc AFTER INSERT OR UPDATE ON receipt_allocations
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION trg_check_receipt_allocation();

-- R-02: at least one active Admin must remain.
CREATE FUNCTION trg_keep_one_admin() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF (OLD.is_admin AND OLD.is_active) AND NOT (NEW.is_admin AND NEW.is_active)
     AND OLD.login <> 'system'
     AND NOT EXISTS (SELECT 1 FROM users WHERE id <> OLD.id AND is_admin AND is_active AND login <> 'system') THEN
    RAISE EXCEPTION 'At least one Admin must stay active';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_users_keep_admin BEFORE UPDATE OF is_admin, is_active ON users
  FOR EACH ROW EXECUTE FUNCTION trg_keep_one_admin();

-- A delivery site's addresses belong to the order's customer and are of the right kind.
CREATE FUNCTION trg_check_site_address() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_customer bigint;
BEGIN
  SELECT customer_id INTO v_customer FROM orders WHERE id = NEW.order_id;
  IF NOT EXISTS (SELECT 1 FROM addresses WHERE id = NEW.delivery_address_id AND customer_id = v_customer AND kind IN ('delivery','both')) THEN
    RAISE EXCEPTION 'Delivery address must be a delivery address of this customer';
  END IF;
  IF NEW.bill_to_address_id IS NOT NULL AND NOT EXISTS
     (SELECT 1 FROM addresses WHERE id = NEW.bill_to_address_id AND customer_id = v_customer AND kind IN ('billing','both')) THEN
    RAISE EXCEPTION 'Bill-to address must be a billing address of this customer';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_site_address BEFORE INSERT OR UPDATE OF delivery_address_id, bill_to_address_id ON order_sites
  FOR EACH ROW EXECUTE FUNCTION trg_check_site_address();

-- =====================================================================
-- 12. Queue operations (FR-PRD-03/06/10/11/12). Always use these: they lock
--     the queue, renumber 1..N and write queue_changes.
-- =====================================================================

CREATE FUNCTION queue_join(p_order bigint, p_user bigint) RETURNS int LANGUAGE plpgsql AS $$
DECLARE v_pos int;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('ssh.production_queue'));
  SELECT coalesce(max(position), 0) + 1 INTO v_pos FROM production_queue;
  INSERT INTO production_queue(order_id, position) VALUES (p_order, v_pos);
  INSERT INTO queue_changes(order_id, change_kind, new_position, requested_by)
  VALUES (p_order, 'joined', v_pos, p_user);
  RETURN v_pos;
END $$;

-- p_kind: priority_request | admin_move. Moves the order and shifts the others.
CREATE FUNCTION queue_move(p_order bigint, p_new int, p_kind text, p_reason text,
                           p_requested_by bigint, p_approved_by bigint, p_request bigint)
RETURNS int LANGUAGE plpgsql AS $$
DECLARE
  v_old  int;
  v_max  int;
BEGIN
  IF p_kind NOT IN ('priority_request','admin_move') THEN
    RAISE EXCEPTION 'Unknown queue move %', p_kind;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ssh.production_queue'));
  SELECT position INTO v_old FROM production_queue WHERE order_id = p_order;
  IF NOT FOUND THEN RAISE EXCEPTION 'Order % is not waiting in the queue', p_order; END IF;
  SELECT max(position) INTO v_max FROM production_queue;
  p_new := greatest(1, least(p_new, v_max));
  IF p_new < v_old THEN
    UPDATE production_queue SET position = position + 1 WHERE position >= p_new AND position < v_old;
  ELSIF p_new > v_old THEN
    UPDATE production_queue SET position = position - 1 WHERE position > v_old AND position <= p_new;
  END IF;
  UPDATE production_queue SET position = p_new WHERE order_id = p_order;
  INSERT INTO queue_changes(order_id, change_kind, old_position, new_position, reason,
                            requested_by, approved_by, approval_request_id)
  VALUES (p_order, p_kind, v_old, p_new, p_reason, p_requested_by, p_approved_by, p_request);
  RETURN p_new;
END $$;

-- p_kind: started | start_out_of_turn | held | cancelled. Removes the order and closes the gap.
CREATE FUNCTION queue_remove(p_order bigint, p_kind text, p_reason text, p_user bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_old int;
BEGIN
  IF p_kind NOT IN ('started','start_out_of_turn','held','cancelled') THEN
    RAISE EXCEPTION 'Unknown queue removal %', p_kind;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('ssh.production_queue'));
  DELETE FROM production_queue WHERE order_id = p_order RETURNING position INTO v_old;
  IF v_old IS NULL THEN RAISE EXCEPTION 'Order % is not in the queue', p_order; END IF;
  UPDATE production_queue SET position = position - 1 WHERE position > v_old;
  INSERT INTO queue_changes(order_id, change_kind, old_position, reason, requested_by)
  VALUES (p_order, p_kind, v_old, p_reason, p_user);
END $$;

-- =====================================================================
-- 13. Touch + audit triggers
-- =====================================================================

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'users','company_profile','fabrics','size_charts','products','transporters',
    'customers','customer_plants','contacts','addresses','leads','activities',
    'sample_sheets','tds_sheets','quotations','cost_sheets','rate_contracts',
    'orders','order_lines','order_sites','buyin_items','jobs','consignments',
    'invoices','shipments']
  LOOP
    EXECUTE format('CREATE TRIGGER trg_touch BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION touch_row()', t);
  END LOOP;

  -- Tables keyed by id
  FOREACH t IN ARRAY ARRAY[
    'users','fabrics','size_charts','products','transporters','production_stages','list_values','spec_fields',
    'company_profile','customers','customer_plants','contacts','addresses','leads','lead_lines','activities',
    'sample_sheets','sample_approvals','tds_sheets','quotations','quotation_lines','cost_sheets',
    'rate_contracts','rate_contract_items','orders','order_lines','order_sites','order_amendments',
    'customer_reminders','approval_requests','jobs','queue_changes','consignments','tracking_events',
    'tracking_followups','shipments','cartons','invoices','receipts','invoice_deductions','documents']
  LOOP
    EXECUTE format('CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION audit_row()', t);
  END LOOP;
END $$;

-- Tables with other keys
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON order_line_sizes
  FOR EACH ROW EXECUTE FUNCTION audit_row('order_line_id','size_code');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON order_site_allocations
  FOR EACH ROW EXECUTE FUNCTION audit_row('order_site_id','order_line_id');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON order_site_allocation_sizes
  FOR EACH ROW EXECUTE FUNCTION audit_row('order_site_id','order_line_id','size_code');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON carton_items
  FOR EACH ROW EXECUTE FUNCTION audit_row('carton_id','order_line_id','size_code');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON buyin_items
  FOR EACH ROW EXECUTE FUNCTION audit_row('order_line_id');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON production_queue
  FOR EACH ROW EXECUTE FUNCTION audit_row('order_id');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON receipt_allocations
  FOR EACH ROW EXECUTE FUNCTION audit_row('receipt_id','invoice_id');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON settings
  FOR EACH ROW EXECUTE FUNCTION audit_row('key');
CREATE TRIGGER trg_audit AFTER INSERT OR UPDATE OR DELETE ON number_series
  FOR EACH ROW EXECUTE FUNCTION audit_row('code');

-- =====================================================================
-- 14. Views used by lists and the dashboard
-- =====================================================================

-- FR-ORD-09 Pending order register: per order, site and line.
CREATE VIEW v_pending_register AS
SELECT o.id AS order_id, o.order_no, o.customer_id, o.customer_po_no, o.dp_date,
       a.order_site_id, a.order_line_id,
       a.qty AS site_qty,
       a.opening_shipped_qty + coalesce(sh.shipped, 0) AS shipped_qty,
       a.short_closed_qty, a.cancelled_qty,
       a.qty - a.short_closed_qty - a.cancelled_qty - a.opening_shipped_qty - coalesce(sh.shipped, 0) AS balance_qty
  FROM orders o
  JOIN order_site_allocations a ON a.order_id = o.id
  LEFT JOIN (
    SELECT s.order_site_id, ci.order_line_id, sum(ci.qty) AS shipped
      FROM shipments s JOIN cartons c ON c.shipment_id = s.id JOIN carton_items ci ON ci.carton_id = c.id
     WHERE s.status = 'dispatched'
     GROUP BY 1, 2) sh
    ON sh.order_site_id = a.order_site_id AND sh.order_line_id = a.order_line_id
 WHERE o.status <> 'cancelled' AND o.deleted_at IS NULL
   AND a.qty - a.short_closed_qty - a.cancelled_qty - a.opening_shipped_qty - coalesce(sh.shipped, 0) > 0;

-- One PRD status per shipment (PRD section 6): packing state from the shipment,
-- transport state from its GR.
CREATE VIEW v_shipment_status AS
SELECT s.id AS shipment_id, s.order_id, s.order_site_id, s.invoice_id, s.consignment_id,
       CASE
         WHEN s.status IN ('packing','packed','cancelled','returned','lost') THEN s.status
         WHEN c.tracking_status = 'in_transit' AND c.last_event_at IS NULL THEN 'dispatched'
         ELSE c.tracking_status
       END AS status,
       (s.status = 'dispatched' AND c.tracking_status IN ('in_transit','out_for_delivery','undelivered')
        AND c.expected_date < current_date) AS is_overdue,
       c.expected_date, c.original_expected_date, c.delivered_on
  FROM shipments s
  LEFT JOIN consignments c ON c.id = s.consignment_id;

-- FR-TRK-03 Overdue consignments (BR-09).
CREATE VIEW v_overdue_consignments AS
SELECT c.*, (current_date - c.expected_date) AS days_late
  FROM consignments c
 WHERE (c.tracking_status IN ('in_transit','out_for_delivery') AND c.expected_date < current_date)
    OR c.tracking_status = 'undelivered'
    OR (c.delivered_short AND c.short_closed_note IS NULL);

-- FR-PAY-03 Invoice state: paid / part paid / overdue / over 45 days are worked out here.
CREATE VIEW v_invoice_ageing AS
SELECT i.*,
       CASE WHEN i.is_cancelled THEN 'cancelled'
            WHEN i.balance <= 0 THEN 'paid'
            WHEN i.balance < i.grand_total THEN 'part_paid'
            ELSE 'unpaid' END AS pay_status,
       (NOT i.is_cancelled AND i.balance > 0 AND i.due_date    < current_date) AS is_overdue,
       (NOT i.is_cancelled AND i.balance > 0 AND i.flag45_date < current_date) AS is_over_45,
       CASE WHEN NOT i.is_cancelled AND i.balance > 0
            THEN greatest(current_date - i.flag45_date, 0) ELSE 0 END AS interest_days
  FROM invoices i;

-- FR-QUO-04 Expired quotations.
CREATE VIEW v_quotation_state AS
SELECT q.*, (q.status = 'sent' AND q.valid_until < current_date) AS is_expired
  FROM quotations q
 WHERE q.deleted_at IS NULL;

-- FR-LEAD-05 Going cold (days from settings, default 15).
CREATE VIEW v_leads_going_cold AS
SELECT l.*
  FROM leads l
 WHERE l.stage NOT IN ('won','lost') AND l.deleted_at IS NULL
   AND coalesce(l.last_activity_at, l.created_at)
       < now() - make_interval(days => coalesce((SELECT (value #>> '{}')::int FROM settings WHERE key = 'going_cold_days'), 15));

-- FR-RC-01 Quantity used against each rate contract item.
CREATE VIEW v_rate_contract_usage AS
SELECT i.id AS rate_contract_item_id, i.rate_contract_id, i.description, i.total_qty,
       coalesce(sum(l.qty) FILTER (WHERE o.status <> 'cancelled' AND l.status <> 'cancelled'), 0) AS ordered_qty
  FROM rate_contract_items i
  LEFT JOIN order_lines l ON l.rate_contract_item_id = i.id
  LEFT JOIN orders o ON o.id = l.order_id
 GROUP BY i.id;

-- =====================================================================
-- 15. Fix every function's search_path so it works whatever the
--     connecting role's default is.
-- =====================================================================
DO $$
DECLARE f record;
BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'ssh' LOOP
    EXECUTE format('ALTER FUNCTION %s SET search_path = ssh, public', f.sig);
  END LOOP;
END $$;

COMMIT;
