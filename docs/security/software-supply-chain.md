# Software supply-chain security

Stage 16 establishes a statically and locally validated trust chain from a Git
revision to Kubernetes admission. Hosted publication, GitHub OIDC, registry
referrers, and Kubernetes admission remain pending because this repository has
no remote, registry identity, or live cluster.

## Trust chain and ownership

```text
source SHA -> trusted release workflow -> build once -> immutable digest
  -> Syft SBOM -> Trivy gate -> SLSA provenance -> keyless signature
  -> reviewed GitOps digest -> Argo CD -> Kyverno -> Argo Rollouts -> Pod
```

The application team owns source, dependencies, Dockerfile, and tests. The CI
platform owns the approved workflow, build, inventory, vulnerability gate,
provenance, signing, and publication. GitOps owns selection of an approved
immutable digest. Kyverno owns admission-time trust enforcement. Kubernetes
runs only what admission accepts.

The release workflow builds and pushes exactly once. Its Buildx output digest
is converted to `repository@sha256:...` and used for Syft, both Trivy passes,
provenance, signing, attestation, and verification. Tags are human aliases; the
digest uniquely identifies the deployed bytes. A Docker build alone is never
production approval.

## Evidence and controls

- **Digest:** identifies the exact image bytes.
- **SBOM:** answers what software is inside. Syft `v1.51.0` inventories the
  final OCI image into SPDX JSON, retained for 30 days as a workflow artifact
  and attached to the digest as a Cosign `spdxjson` OCI attestation/referrer.
- **Vulnerability report:** answers which known findings affect that software.
  Trivy `v0.73.0` scans the exact digest. The initial gate rejects fixable
  `HIGH` and `CRITICAL` findings (`ignore-unfixed`). JSON is retained for 30
  days. Exceptions require a reviewed policy change.
- **Provenance:** describes where and how the artifact was built. GitHub's
  recognized build-provenance action binds the digest to the immutable source
  SHA and workflow identity with predicate `https://slsa.dev/provenance/v1`,
  aligned to SLSA `v1.2`. This is SLSA-compatible provenance, not a formal
  SLSA Build Level claim.
- **Signature:** proves an approved workload identity signed the artifact.
  Cosign `v3.1.2` uses standard v3 Sigstore bundles/referrers. It does not
  replace provenance, inventory, vulnerability evidence, or digest identity.

OCI labels preserve revision and add source, version, and creation metadata.
The immutable commit SHA—not moving branch `main`—is the source identity.

## Keyless identity and verification

Traditional signing stores a private key in a CI secret. Keyless signing uses
the GitHub Actions workload, OIDC, a short-lived Fulcio identity, and Sigstore
trust/transparency infrastructure. No long-lived signing key or
`COSIGN_PASSWORD` belongs in this repository.

Verification requires issuer `https://token.actions.githubusercontent.com` and
the exact release-workflow certificate subject. Kyverno applies the same
boundary; a signature from an unrelated Sigstore user is not trusted. The
policy contains `REPLACE_WITH_OWNER/REPLACE_WITH_REPOSITORY`: **the trust
identity must be replaced before enforcement**. With no Git remote, hosted OIDC
signing, the real subject, registry publication, transparency evidence, and OCI
attestation discovery have not been exercised.

## Promotion and admission

The release workflow prints the immutable promotion input but never edits Git
or invokes `kubectl`, Helm, or Argo CD. Promotion is a separate reviewed PR that
replaces the production sentinel with the approved digest. Digest wins over
tag. Development and staging may use reviewed tags; production requires a
digest. The all-zero digest is an explicit non-live sentinel, not an artifact.

Argo CD submits the digest-qualified Rollout. Pod creation reaches admission;
Kyverno verifies repository scope, issuer, and workflow subject. Trusted images
are admitted and untrusted images rejected. Argo Rollouts cannot bypass
admission. `mutateDigest` is disabled because GitOps owns artifact identity.

The narrow `ClusterPolicy` matches only the Demo API repository in
`demo-api-production`; Istio, Prometheus, Argo CD, Kyverno, and other workloads
are unaffected. The destination mode is Enforce, but the first cluster rollout
must use Audit, inspect PolicyReports, exercise signed and unsigned cases, then
switch to Enforce. Static fixtures cover trusted, unsigned, wrong-identity,
mutable-tag, and unrelated-image contracts. Cryptographic admission remains
pending a published signed image and cluster.

Kyverno installation supplies the `ClusterPolicy` CRD. The policy file is a
`ClusterPolicy` custom resource consumed by the controller, not the CRD itself.

## Threat model

| Attack | Control |
| --- | --- |
| Malicious bytes replace a registry tag | Reviewed digest plus signature verification |
| An unrelated Sigstore identity signs an image | Exact issuer and workflow subject |
| A dependency has a known severe, fixable CVE | Trivy release gate |
| Package contents are unknown | Syft image SBOM |
| Build origin is unknown | SLSA-compatible provenance |
| Someone manually submits an unsigned Demo API image | Kyverno admission rejection |

## Validation boundary

`make supply-chain-check` validates workflow permissions, versions, digest use,
evidence linkage, placeholders, and scope. `make supply-chain-local` builds the
distroless image and scans OCI layers directly with pinned Syft and Trivy; it
does not run a package manager inside the image. `make kyverno-platform-check`
renders official chart `3.8.2` for Kyverno `v1.18.2` and validates its narrow
topology and CLI pin.

Temporary local evidence is discarded. Hosted artifacts and attestations exist
only after a real release. No claim is made about push, keyless signature,
signed-image acceptance, unsigned-image rejection, or live admission.
