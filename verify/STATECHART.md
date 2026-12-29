# Orvexa Formal State Machine Verification (`pkg/verify`)

- **Model**: `orvexa.verify.OrvexaModel` (`verify/model.blood`) implementing `verify.Model<OrvexaState, OrvexaAct>` and `verify.Named<OrvexaAct>` with `@derive(verify.Statechart)` on `ModelPhase` and `OrvexaState`.
- **Exhaustive Exploration Verdict**: `PROVED orvexa_lifecycle (185 states, 278 edges, depth 18)` (`Spec.explore`, zero bounds, `is_exhausted() == true`).
- **Conformance Verdict**: `PROVED` (`Spec.conform` against `orvexa.verify.DomainLifecycleSut` wrapping real `orvexa.domain.CaseLifecycle.transition`, plus exhaustive trace replay against real `orvexa.pipeline.LeaseBook` + linear `AgentLease`).
- **Proved Invariants**:
  1. No assessment can reach `Released` without a clinician signature, citations, and `for_clinician_review` from any reachable state (including every error and retry path).
  2. No case is ever assigned to two specialist agents at once, and `AgentLease` is never leaked outside `Assigned | Retrieving | Synthesized`.
  3. Once `Signed` or `Released`, assessment content and clinician signature are immutable.
  4. Every error and retry path (`Failed -> Intake`, `Rejected -> Routed`) returns to a legal state within `RetryCount` (`0..=5`).
- **Fail-First Mutation Gate (`verify.breaks` / `verify.assert_all_break`)**:
  - `unsigned_inreview_to_released` -> `Caught` (`release custom:unsigned_release`)
  - `double_specialist_assignment` -> `Caught` (`lease custom:double_assignment`)
  - `mutate_content_after_sign` -> `Caught` (`immutability custom:mutated_after_sign`)
  - `illegal_failed_to_released` -> `Caught` (`release custom:unsigned_release`)

## Rendered Mermaid `stateDiagram-v2` (`verify.Spec.render_statechart`)

```mermaid
stateDiagram-v2
    %% suite: orvexa_lifecycle
    %% verdict: PROVED orvexa_lifecycle (185 states, 278 edges, depth 18)
    state "Intake" as Intake
    state "Routed" as Routed
    state "Assigned" as Assigned
    state "Retrieving" as Retrieving
    state "Synthesized" as Synthesized
    state "InReview (For Clinician Review)" as InReview
    state "Rejected" as Rejected
    state "Signed" as Signed
    state "Released" as Released
    state "Failed" as Failed
    [*] --> Intake
    Intake --> Routed : route
    Intake --> Failed : fail_step
    Routed --> Assigned : assign_cardiology
    Routed --> Assigned : assign_neurology
    Routed --> Failed : fail_step
    Failed --> Intake : retry_failed
    Assigned --> Retrieving : start_retrieve
    Assigned --> Failed : fail_step
    Retrieving --> Synthesized : synthesize
    Retrieving --> Failed : fail_step
    Synthesized --> InReview : enter_review
    Synthesized --> Failed : fail_step
    InReview --> Signed : accept_and_sign
    InReview --> Signed : edit_and_sign
    InReview --> Rejected : reject_in_review
    InReview --> Failed : fail_step
    Signed --> Released : release
    Rejected --> Routed : reroute_rejected
    Released --> [*]
```
