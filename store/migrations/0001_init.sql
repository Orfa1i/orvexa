-- Orvexa initial schema (PostgreSQL 14+).
-- Every table carries tenant_id in its primary key and every lookup is composite
-- (tenant_id, ...), so a query that omits the tenant cannot address a row by id alone.
-- Row-level security is enabled as defense in depth: the application must still use TenantScope.

CREATE TABLE tenants (
    tenant_id      BIGINT PRIMARY KEY CHECK (tenant_id > 0),
    slug           TEXT NOT NULL UNIQUE CHECK (slug ~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'),
    display_name   TEXT NOT NULL,
    key_digest_hi  BIGINT NOT NULL,
    key_digest_lo  BIGINT NOT NULL,
    created_at     BIGINT NOT NULL CHECK (created_at >= 0),
    UNIQUE (key_digest_hi, key_digest_lo)
);

CREATE TABLE clinicians (
    tenant_id     BIGINT NOT NULL REFERENCES tenants(tenant_id) ON DELETE CASCADE,
    clinician_id  BIGINT NOT NULL CHECK (clinician_id > 0),
    display_name  TEXT NOT NULL,
    PRIMARY KEY (tenant_id, clinician_id)
);

CREATE TABLE patients (
    tenant_id    BIGINT NOT NULL REFERENCES tenants(tenant_id) ON DELETE CASCADE,
    patient_id   BIGINT NOT NULL CHECK (patient_id > 0),
    age_months   SMALLINT NOT NULL CHECK (age_months >= 0 AND age_months <= 2400),
    sex          TEXT NOT NULL CHECK (sex IN ('female', 'male', 'other', 'unknown')),
    PRIMARY KEY (tenant_id, patient_id)
);

CREATE TABLE cases (
    tenant_id                BIGINT NOT NULL REFERENCES tenants(tenant_id) ON DELETE CASCADE,
    case_id                  BIGINT NOT NULL CHECK (case_id > 0),
    patient_id               BIGINT NOT NULL,
    ordering_clinician_id    BIGINT NOT NULL,
    complaint                TEXT NOT NULL,
    vitals                   JSONB NOT NULL DEFAULT '{}'::jsonb,
    state                    JSONB NOT NULL,
    assessment               JSONB,
    created_at               BIGINT NOT NULL,
    updated_at               BIGINT NOT NULL,
    PRIMARY KEY (tenant_id, case_id),
    FOREIGN KEY (tenant_id, patient_id) REFERENCES patients(tenant_id, patient_id),
    FOREIGN KEY (tenant_id, ordering_clinician_id) REFERENCES clinicians(tenant_id, clinician_id)
);

CREATE INDEX cases_tenant_updated_idx ON cases (tenant_id, case_id);

CREATE TABLE case_idempotency (
    tenant_id   BIGINT NOT NULL,
    idem_key    TEXT NOT NULL CHECK (length(idem_key) >= 8 AND length(idem_key) <= 64),
    case_id     BIGINT NOT NULL,
    PRIMARY KEY (tenant_id, idem_key),
    FOREIGN KEY (tenant_id, case_id) REFERENCES cases(tenant_id, case_id) ON DELETE CASCADE
);

-- Append-only, hash-chained audit log. No UPDATE or DELETE is granted to the application role.
CREATE TABLE audit_entries (
    tenant_id    BIGINT NOT NULL REFERENCES tenants(tenant_id) ON DELETE CASCADE,
    seq          BIGINT NOT NULL CHECK (seq >= 1),
    at           BIGINT NOT NULL,
    kind         TEXT NOT NULL,
    prev_hi      BIGINT NOT NULL,
    prev_lo      BIGINT NOT NULL,
    hash_hi      BIGINT NOT NULL,
    hash_lo      BIGINT NOT NULL,
    PRIMARY KEY (tenant_id, seq),
    UNIQUE (tenant_id, hash_hi, hash_lo)
);

CREATE OR REPLACE FUNCTION audit_entries_append_only() RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'audit_entries is append-only';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER audit_entries_no_update
    BEFORE UPDATE OR DELETE ON audit_entries
    FOR EACH ROW EXECUTE FUNCTION audit_entries_append_only();

-- Defense in depth: row-level security keyed on the transaction-local tenant setting.
-- The app sets this only after verifying the API key and minting a TenantScope.
CREATE FUNCTION orvexa_current_tenant() RETURNS BIGINT AS $$
    SELECT NULLIF(current_setting('orvexa.tenant_id', true), '')::BIGINT;
$$ LANGUAGE sql STABLE;

ALTER TABLE clinicians ENABLE ROW LEVEL SECURITY;
ALTER TABLE patients ENABLE ROW LEVEL SECURITY;
ALTER TABLE cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE case_idempotency ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_entries ENABLE ROW LEVEL SECURITY;

CREATE POLICY clinicians_tenant ON clinicians
    USING (tenant_id = orvexa_current_tenant()) WITH CHECK (tenant_id = orvexa_current_tenant());
CREATE POLICY patients_tenant ON patients
    USING (tenant_id = orvexa_current_tenant()) WITH CHECK (tenant_id = orvexa_current_tenant());
CREATE POLICY cases_tenant ON cases
    USING (tenant_id = orvexa_current_tenant()) WITH CHECK (tenant_id = orvexa_current_tenant());
CREATE POLICY case_idempotency_tenant ON case_idempotency
    USING (tenant_id = orvexa_current_tenant()) WITH CHECK (tenant_id = orvexa_current_tenant());
CREATE POLICY audit_entries_tenant ON audit_entries
    USING (tenant_id = orvexa_current_tenant()) WITH CHECK (tenant_id = orvexa_current_tenant());
