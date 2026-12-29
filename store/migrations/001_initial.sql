-- Orvexa Initial Multi-Tenant PostgreSQL Schema (001_initial.sql)
-- Every table carries `tenant_id BIGINT NOT NULL` with composite keys scoped by `tenant_id`.
-- NOTE: Executed inside `sql.migrate` transaction wrapper (no top-level BEGIN/COMMIT).

CREATE TABLE IF NOT EXISTS tenants (
    tenant_id BIGINT PRIMARY KEY CHECK (tenant_id >= 1),
    created_at_ns BIGINT NOT NULL CHECK (created_at_ns >= 1),
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE IF NOT EXISTS cases (
    tenant_id BIGINT NOT NULL,
    case_id BIGINT NOT NULL CHECK (case_id >= 1),
    patient_id BIGINT NOT NULL CHECK (patient_id >= 1),
    age_months INTEGER NOT NULL CHECK (age_months >= 0 AND age_months <= 1500),
    heart_rate INTEGER NOT NULL CHECK (heart_rate >= 20 AND heart_rate <= 300),
    systolic_bp INTEGER NOT NULL CHECK (systolic_bp >= 40 AND systolic_bp <= 320),
    diastolic_bp INTEGER NOT NULL CHECK (diastolic_bp >= 20 AND diastolic_bp <= 220),
    spo2 SMALLINT NOT NULL CHECK (spo2 >= 40 AND spo2 <= 100),
    resp_rate SMALLINT NOT NULL CHECK (resp_rate >= 4 AND resp_rate <= 80),
    temp_tenths_c INTEGER NOT NULL CHECK (temp_tenths_c >= 250 AND temp_tenths_c <= 450),
    chief_complaint_enc BYTEA NOT NULL,
    clinical_notes_enc BYTEA NOT NULL,
    suspected_icd10 TEXT,
    state TEXT NOT NULL,
    assigned_agent TEXT,
    retry_count SMALLINT NOT NULL DEFAULT 0 CHECK (retry_count >= 0 AND retry_count <= 5),
    idempotency_key TEXT,
    created_at_ns BIGINT NOT NULL CHECK (created_at_ns >= 1),
    updated_at_ns BIGINT NOT NULL CHECK (updated_at_ns >= 1),
    PRIMARY KEY (tenant_id, case_id),
    UNIQUE (tenant_id, idempotency_key),
    FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id)
);

CREATE TABLE IF NOT EXISTS case_medications (
    tenant_id BIGINT NOT NULL,
    case_id BIGINT NOT NULL,
    seq INTEGER NOT NULL CHECK (seq >= 0),
    snomed_code TEXT NOT NULL,
    dosage_mg INTEGER NOT NULL CHECK (dosage_mg >= 1 AND dosage_mg <= 100000),
    PRIMARY KEY (tenant_id, case_id, seq),
    FOREIGN KEY (tenant_id, case_id) REFERENCES cases(tenant_id, case_id)
);

CREATE TABLE IF NOT EXISTS assessments (
    tenant_id BIGINT NOT NULL,
    case_id BIGINT NOT NULL,
    specialty TEXT NOT NULL,
    agent_label TEXT NOT NULL,
    confidence TEXT NOT NULL,
    source_mask SMALLINT NOT NULL CHECK (source_mask >= 0 AND source_mask <= 15),
    summary_enc BYTEA NOT NULL,
    for_clinician_review BOOLEAN NOT NULL DEFAULT TRUE,
    created_at_ns BIGINT NOT NULL CHECK (created_at_ns >= 1),
    PRIMARY KEY (tenant_id, case_id),
    FOREIGN KEY (tenant_id, case_id) REFERENCES cases(tenant_id, case_id)
);

CREATE TABLE IF NOT EXISTS citations (
    tenant_id BIGINT NOT NULL,
    case_id BIGINT NOT NULL,
    seq INTEGER NOT NULL CHECK (seq >= 0),
    source TEXT NOT NULL,
    external_id TEXT NOT NULL,
    icd10_code TEXT,
    snomed_code TEXT,
    PRIMARY KEY (tenant_id, case_id, seq),
    FOREIGN KEY (tenant_id, case_id) REFERENCES assessments(tenant_id, case_id)
);

CREATE TABLE IF NOT EXISTS clinician_signatures (
    tenant_id BIGINT NOT NULL,
    signature_id BIGINT NOT NULL CHECK (signature_id >= 1),
    case_id BIGINT NOT NULL,
    clinician_id BIGINT NOT NULL CHECK (clinician_id >= 1),
    decision TEXT NOT NULL,
    signed_at_ns BIGINT NOT NULL CHECK (signed_at_ns >= 1),
    PRIMARY KEY (tenant_id, signature_id),
    UNIQUE (tenant_id, case_id),
    FOREIGN KEY (tenant_id, case_id) REFERENCES cases(tenant_id, case_id)
);

CREATE TABLE IF NOT EXISTS audit_log (
    tenant_id BIGINT NOT NULL,
    seq BIGINT NOT NULL CHECK (seq >= 1),
    case_id BIGINT NOT NULL CHECK (case_id >= 1),
    clinician_id BIGINT CHECK (clinician_id IS NULL OR clinician_id >= 1),
    timestamp_ns BIGINT NOT NULL CHECK (timestamp_ns >= 1),
    event_kind TEXT NOT NULL,
    payload_hash CHAR(64) NOT NULL,
    prev_hash CHAR(64) NOT NULL,
    entry_hash CHAR(64) NOT NULL,
    PRIMARY KEY (tenant_id, seq),
    FOREIGN KEY (tenant_id) REFERENCES tenants(tenant_id)
);

CREATE INDEX IF NOT EXISTS idx_cases_tenant_state ON cases (tenant_id, state, case_id);
CREATE INDEX IF NOT EXISTS idx_audit_tenant_case ON audit_log (tenant_id, case_id, seq);
