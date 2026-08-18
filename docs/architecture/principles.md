# Architectural principles

1. **Git is the source of truth.** Reviewed, versioned desired state is the
   durable record for production configuration.
2. **CI does not directly deploy production workloads.** CI creates verified
   artifacts and desired-state proposals; a reconciler applies approved state.
3. **Prefer immutable artifacts.** A release identity must resolve to the same
   content throughout promotion and rollback.
4. **Deployments must be observable.** Metrics, logs, traces, and release events
   are part of the delivery contract, not optional follow-up work.
5. **Progression must be measurable.** Promotion criteria use explicit signals,
   thresholds, windows, and evidence.
6. **Unhealthy releases must be abortable.** Strategies require bounded failure
   handling and a known safe state.
7. **Deployment and feature rollback are different mechanisms.** Artifact
   rollback and runtime feature exposure have separate controls and audit trails.
8. **Capabilities are reusable.** Platform defaults and interfaces should serve
   multiple workloads rather than embed one service's assumptions.
9. **Security policy is automated.** Versioned checks and admission controls are
   preferred over undocumented manual review.
10. **Production changes are auditable.** The actor, intent, review, artifact,
    desired state, and outcome should be traceable.
11. **Infrastructure is reproducible.** Environments should be declarative,
    reviewable, and rebuildable from versioned definitions.
12. **Feature flags are provider-neutral at the application boundary.**
    Applications use OpenFeature rather than a vendor-specific API.
13. **Validation claims are evidence-based.** `IMPLEMENTED` does not mean
    `VALIDATED`; runtime status records the environment and exercised behavior.
14. **Secure failure is explicit.** Missing signals, failed verification, or
    uncertain policy outcomes should stop progression rather than imply success.
15. **Complexity is earned incrementally.** Each roadmap stage establishes a
    tested contract before dependent capabilities are introduced.
