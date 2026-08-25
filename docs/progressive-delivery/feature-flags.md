# Feature flag platform

## Two independent control planes

Deployment progression answers which application version receives traffic. Argo Rollouts, Istio, Prometheus analysis, and rollback own that decision. Feature progression answers which functionality a request receives. OpenFeature, its provider, flagd, and Git-owned definitions own that decision. Canary weights are never copied into feature percentages, and AnalysisTemplates never mutate flags.

For example, Argo Rollouts can place version v2 at 100% while `demo-response-v2` moves independently from 0% to 10%, 50%, and 100%. All requests execute v2 code, but only the deterministic feature cohort receives the additive `experience: v2` response. A product problem can move the flag from 10% to off without building an image, creating a Rollout, or returning to v1.

## Request control flow

```text
HTTP request
  -> trusted evaluation context (demo: X-Demo-User)
  -> application feature service
  -> OpenFeature client
  -> official flagd provider
  -> environment flagd service
  -> Git-owned flag definition
       | off -> established response
       | on  -> additive feature response
```

Application business logic depends on the vendor-neutral OpenFeature client through a small semantic feature service. Only initialization imports the official flagd provider, so replacing the platform backend does not rewrite handlers. `X-Demo-User` supplies the OpenFeature `targetingKey` solely for demonstration. It is not authentication, identity proof, authorization, or an entitlement boundary, and it is not logged or attached to metrics/traces. Production targeting must originate from trusted authenticated context.

## Definitions, targeting, and rollback

Development assigns targeted requests 100% on, staging 50%, and production 10%. Requests without a targeting key resolve conservatively to off. flagd owns deterministic hashing, so a stable key remains in the same variant for a given definition; the application implements no custom bucketing. `demo-enhancement-enabled` defaults off in every environment and is the feature-specific kill switch. Neither flag can stop the service.

Every call supplies `false` as its safe default. If flagd is absent, disconnected, unready, or returns an evaluation error, OpenFeature returns established behavior. Feature infrastructure is not a readiness dependency. Evaluations produce only the bounded Prometheus metric `progressive_demo_api_feature_flag_evaluations_total{flag,variant,reason}`. Targeting keys, request IDs, trace IDs, and users are excluded. Per-request evaluation logging is intentionally absent.

A production change follows request -> Git PR -> review -> merge -> Argo CD -> ConfigMap -> projected file -> flagd reload -> new evaluations. Argo CD owns desired ConfigMap state, flagd owns loading/evaluation, and the application owns stable keys, defaults, and code paths. No runtime controller rewrites desired state. GitOps supplies audit and reproducibility but may be slower than a future emergency path. A future privileged IDP disable API would require audit and Git backfill; Stage 15 does not implement that bypass or UI.

## Lifecycle and security

Temporary flags follow create -> off -> internal targeting -> small cohort -> larger cohort -> 100% -> observe -> make the new path permanent -> remove the old branch/evaluation -> deploy -> delete configuration. The catalog records key, description, owner, type, purpose, creation date, review date, and permanence. Cleanup is manual. At large engineering scale, stale flags cause testing explosion, confusing behavior, and reliability/security debt; a future IDP should surface owner, age, rollout, expiry, cleanup state, history, and controlled disable/change actions.

Feature flags are configuration, not secret storage. Definitions must not contain credentials, tokens, private data, or sensitive targeting context. Flags must never substitute for authentication, authorization, or server-side entitlement checks. Hiding a feature does not secure it.

## Runtime boundaries

Static/local evidence covers OpenFeature abstraction, safe fallback, classic/new behavior, bounded metrics, definition structure and metadata, environment isolation, chart/GitOps rendering, and pinned local flagd evaluation when the integration target succeeds. Kubernetes deployment, ConfigMap projection timing, live RPC/reconnect behavior, dynamic reload, traffic distribution, and emergency operations remain runtime pending.
