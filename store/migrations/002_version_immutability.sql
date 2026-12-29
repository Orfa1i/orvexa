-- 002: optimistic-concurrency version + database-level immutability of signed records (P-7, P-2).
ALTER TABLE cases ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1);

CREATE OR REPLACE FUNCTION orvexa_cases_immutable() RETURNS trigger AS $$
BEGIN
    IF OLD.state = 'Released' THEN
        RAISE EXCEPTION 'orvexa: released case is immutable' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF OLD.state = 'Signed' AND NEW.state <> 'Released' THEN
        RAISE EXCEPTION 'orvexa: signed case may only transition to Released' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF NEW.version <> OLD.version + 1 THEN
        RAISE EXCEPTION 'orvexa: case version must advance by exactly 1' USING ERRCODE = 'serialization_failure';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS orvexa_cases_immutable_trg ON cases;
CREATE TRIGGER orvexa_cases_immutable_trg BEFORE UPDATE ON cases
    FOR EACH ROW EXECUTE FUNCTION orvexa_cases_immutable();

CREATE OR REPLACE FUNCTION orvexa_signed_children_immutable() RETURNS trigger AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM cases c WHERE c.tenant_id = OLD.tenant_id AND c.case_id = OLD.case_id
               AND c.state IN ('Signed', 'Released')) THEN
        RAISE EXCEPTION 'orvexa: assessment/signature of a signed case is immutable' USING ERRCODE = 'integrity_constraint_violation';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS orvexa_assessments_immutable_trg ON assessments;
CREATE TRIGGER orvexa_assessments_immutable_trg BEFORE UPDATE OR DELETE ON assessments
    FOR EACH ROW EXECUTE FUNCTION orvexa_signed_children_immutable();

DROP TRIGGER IF EXISTS orvexa_signatures_immutable_trg ON clinician_signatures;
CREATE TRIGGER orvexa_signatures_immutable_trg BEFORE UPDATE OR DELETE ON clinician_signatures
    FOR EACH ROW EXECUTE FUNCTION orvexa_signed_children_immutable();
