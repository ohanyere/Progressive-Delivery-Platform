#!/usr/bin/env python3
"""Validate Stage 16 trust contracts without claiming hosted execution."""

from pathlib import Path
import re
import sys

import yaml

root = Path(__file__).resolve().parents[2]
versions = dict(
    line.split("=", 1)
    for line in (root / "platform/supply-chain/version.env").read_text().splitlines()
    if line and not line.startswith("#")
)
assert versions == {
    "COSIGN_VERSION": "v3.1.2",
    "SYFT_VERSION": "v1.51.0",
    "TRIVY_VERSION": "v0.73.0",
    "KYVERNO_VERSION": "v1.18.2",
    "KYVERNO_HELM_CHART_VERSION": "3.8.2",
    "KYVERNO_NAMESPACE": "kyverno",
    "SLSA_SPEC_VERSION": "v1.2",
}

ci = yaml.safe_load((root / ".github/workflows/ci.yml").read_text())
release_text = (root / ".github/workflows/release-image.yml").read_text()
release = yaml.safe_load(release_text)
assert ci["permissions"] == {"contents": "read"}
assert release["permissions"] == {"contents": "read"}
assert set(release["on"]) == {"workflow_dispatch"}
job = release["jobs"]["release"]
assert job["permissions"] == {
    "contents": "read", "packages": "write", "id-token": "write", "attestations": "write"
}
steps = job["steps"]
joined = yaml.safe_dump(release, sort_keys=False)
assert sum(step.get("name") == "Build once and publish" for step in steps) == 1
assert "docker/build-push-action@10e90e3645eae34f1e60eeb005ba3a3d33f178e8" in joined
assert "steps.build.outputs.digest" in joined
assert "syft-version: ${{ env.SYFT_VERSION }}" in joined
assert "spdx-json=demo-api.spdx.json" in joined
assert joined.count("image-ref: ${{ steps.artifact.outputs.reference }}") == 2
assert "severity: HIGH,CRITICAL" in joined and "ignore-unfixed: true" in joined
assert "https://slsa.dev/provenance/v1" in joined
assert "actions/attest-build-provenance@43d14bc2b83dec42d39ecae14e916627a18bb661" in joined
assert "cosign sign --yes \"${ARTIFACT}\"" in release_text
assert "cosign attest --yes --type spdxjson" in release_text
assert "cosign verify \"${ARTIFACT}\"" in release_text
assert release_text.count("cosign verify-attestation \"${ARTIFACT}\"") == 2
assert '--type "${SLSA_PREDICATE_TYPE}"' in release_text
assert "--type spdxjson" in release_text
assert "https://token.actions.githubusercontent.com" in joined
for forbidden in ("kubectl ", "helm upgrade", "argocd app sync", "contents: write", "actions: write"):
    assert forbidden not in joined, forbidden

production = yaml.safe_load(
    (root / "gitops/environments/production/demo-api-values.yaml").read_text()
)
digest = production["image"]["digest"]
assert digest == "sha256:" + "0" * 64
assert production["image"]["tag"] != "latest"

policy = yaml.safe_load((root / "platform/kyverno/policies/verify-demo-api.yaml").read_text())
assert policy["kind"] == "ClusterPolicy"
assert policy["spec"]["validationFailureAction"] == "Enforce"
digest_rule, rule = policy["spec"]["rules"]
assert digest_rule["name"] == "require-immutable-demo-api-digest"
assert digest_rule["validate"]["failureAction"] == "Enforce"
assert "@sha256:*" in str(digest_rule["validate"]["pattern"])
assert rule["match"]["any"][0]["resources"]["namespaces"] == ["demo-api-production"]
verification = rule["verifyImages"][0]
assert verification["imageReferences"] == ["registry.example.invalid/progressive-demo-api*"]
assert verification["required"] is True
assert verification["verifyDigest"] is True
assert verification["mutateDigest"] is False
keyless = verification["attestors"][0]["entries"][0]["keyless"]
assert keyless["issuer"] == "https://token.actions.githubusercontent.com"
assert "REPLACE_WITH_OWNER/REPLACE_WITH_REPOSITORY" in keyless["subject"]

cases = yaml.safe_load((root / "platform/kyverno/tests/contract-cases.yaml").read_text())
expectations = {case["name"]: case["expected"] for case in cases["cases"]}
assert expectations == {
    "trusted-signed-digest": "admit-after-cryptographic-verification",
    "unsigned-digest": "reject",
    "wrong-signer": "reject",
    "mutable-production-tag": "reject-before-admission",
    "unrelated-platform-image": "not-matched",
}

for path in root.rglob("*"):
    if ".git" in path.parts or not path.is_file():
        continue
    assert path.suffix.lower() not in {".pem", ".key", ".p12", ".pfx"}, path

print("Supply-chain workflow, digest, identity, and policy contracts passed.")
