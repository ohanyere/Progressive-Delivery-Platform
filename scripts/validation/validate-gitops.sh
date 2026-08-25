#!/usr/bin/env bash

set -euo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly GITOPS_DIR="${ROOT_DIR}/gitops"
readonly PROJECT_FILE="${GITOPS_DIR}/projects/progressive-delivery.yaml"
readonly APPLICATION_SET_FILE="${GITOPS_DIR}/applications/demo-api.yaml"
readonly CHART_DIR="${ROOT_DIR}/deploy/helm/demo-api"
readonly PLACEHOLDER_REPOSITORY="https://example.invalid/progressive-delivery.git"

for command in helm mktemp python3; do
  if ! command -v "${command}" >/dev/null 2>&1; then
    echo "required command not found: ${command}" >&2
    exit 1
  fi
done
if ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "required Python module not found: yaml" >&2
  exit 1
fi

crd_manifest=""
if [[ "${1:-}" == "--crd-manifest" ]]; then
  crd_manifest="${2:?CRD manifest path is required}"
  if ! python3 -c 'import jsonschema' >/dev/null 2>&1; then
    echo "required Python module not found: jsonschema" >&2
    exit 1
  fi
fi

temporary_dir="$(mktemp -d)"
trap 'rm -rf "${temporary_dir}"' EXIT INT TERM

for environment in dev staging production; do
  values_file="${GITOPS_DIR}/environments/${environment}/demo-api-values.yaml"
  if [[ ! -f "${values_file}" ]]; then
    echo "missing environment values: ${values_file}" >&2
    exit 1
  fi
  helm template demo-api "${CHART_DIR}" \
    --namespace "demo-api-${environment}" \
    --values "${values_file}" >"${temporary_dir}/${environment}.yaml"
done

python_args=(
  "${PROJECT_FILE}"
  "${APPLICATION_SET_FILE}"
  "${GITOPS_DIR}"
  "${CHART_DIR}"
  "${PLACEHOLDER_REPOSITORY}"
  "${temporary_dir}"
)
if [[ -n "${crd_manifest}" ]]; then
  python_args+=("${crd_manifest}")
fi

python3 - "${python_args[@]}" <<'PY'
import copy
import pathlib
import sys

import yaml

project_path = pathlib.Path(sys.argv[1])
appset_path = pathlib.Path(sys.argv[2])
gitops = pathlib.Path(sys.argv[3])
chart = pathlib.Path(sys.argv[4])
placeholder = sys.argv[5]
renders = pathlib.Path(sys.argv[6])

project = yaml.safe_load(project_path.read_text(encoding="utf-8"))
appset = yaml.safe_load(appset_path.read_text(encoding="utf-8"))

assert project["apiVersion"] == "argoproj.io/v1alpha1"
assert project["kind"] == "AppProject"
assert project["metadata"] == {"name": "progressive-delivery", "namespace": "argocd"}
assert project["spec"]["sourceRepos"] == [placeholder]
expected_namespaces = {
    "demo-api-dev", "demo-api-staging", "demo-api-production"
}
destinations = project["spec"]["destinations"]
assert {item["namespace"] for item in destinations} == expected_namespaces
assert {item["server"] for item in destinations} == {"https://kubernetes.default.svc"}
assert "clusterResourceWhitelist" not in project["spec"]
assert project["spec"]["namespaceResourceWhitelist"] == [
    {"group": "", "kind": "Service"},
    {"group": "argoproj.io", "kind": "Rollout"},
    {"group": "networking.istio.io", "kind": "VirtualService"},
    {"group": "monitoring.coreos.com", "kind": "PodMonitor"},
]

assert appset["apiVersion"] == "argoproj.io/v1alpha1"
assert appset["kind"] == "ApplicationSet"
assert appset["metadata"] == {"name": "demo-api", "namespace": "argocd"}
assert appset["spec"]["goTemplate"] is True
assert appset["spec"]["goTemplateOptions"] == ["missingkey=error"]
generators = appset["spec"]["generators"]
assert len(generators) == 1 and set(generators[0]) == {"list"}
elements = generators[0]["list"]["elements"]
assert {item["environment"] for item in elements} == {"dev", "staging", "production"}
assert {item["namespace"] for item in elements} == expected_namespaces

template = appset["spec"]["template"]
spec = template["spec"]
assert spec["project"] == "progressive-delivery"
assert spec["source"]["repoURL"] == placeholder
assert spec["source"]["targetRevision"] == "main"
assert spec["source"]["path"] == "deploy/helm/demo-api"
assert spec["source"]["helm"]["releaseName"] == "demo-api"
assert spec["source"]["helm"]["valueFiles"] == [
    "../../../gitops/environments/{{ .environment }}/demo-api-values.yaml"
]
assert spec["destination"]["server"] == "https://kubernetes.default.svc"
automated = spec["syncPolicy"]["automated"]
assert automated == {"prune": True, "selfHeal": True, "allowEmpty": False}
sync_options = set(spec["syncPolicy"]["syncOptions"])
assert sync_options == {
    "ApplyOutOfSyncOnly=true",
    "RespectIgnoreDifferences=true",
    "FailOnSharedResource=true",
}
assert not any(option.startswith("CreateNamespace=") for option in sync_options)

assert spec["ignoreDifferences"] == [
    {
        "group": "networking.istio.io",
        "kind": "VirtualService",
        "name": "demo-api-progressive-demo-api-traffic",
        "jqPathExpressions": [
            '.spec.http[] | select(.name == "primary").route[].weight'
        ],
    },
    {
        "group": "",
        "kind": "Service",
        "jsonPointers": ["/spec/selector/rollouts-pod-template-hash"],
    },
]
assert "managedFieldsManagers" not in str(spec["ignoreDifferences"])
assert "finalizers" not in template["metadata"]

def replace(value, environment, namespace):
    if isinstance(value, str):
        return value.replace("{{ .environment }}", environment).replace(
            "{{ .namespace }}", namespace
        )
    if isinstance(value, list):
        return [replace(item, environment, namespace) for item in value]
    if isinstance(value, dict):
        return {
            replace(key, environment, namespace): replace(item, environment, namespace)
            for key, item in value.items()
        }
    return value

applications = []
for element in elements:
    environment = element["environment"]
    namespace = element["namespace"]
    application = {
        "apiVersion": "argoproj.io/v1alpha1",
        "kind": "Application",
        **replace(copy.deepcopy(template), environment, namespace),
    }
    applications.append(application)
    assert application["metadata"]["name"] == f"demo-api-{environment}"
    assert application["spec"]["destination"]["namespace"] == namespace
    relative_values = application["spec"]["source"]["helm"]["valueFiles"][0]
    values_path = (chart / relative_values).resolve()
    assert values_path == (gitops / "environments" / environment / "demo-api-values.yaml").resolve()

    values = yaml.safe_load(values_path.read_text(encoding="utf-8"))
    assert values["delivery"]["strategy"] == "canary"
    assert values["delivery"]["profile"] == "standard-production"
    assert values["image"]["repository"] == "registry.example.invalid/progressive-demo-api"
    assert values["image"]["tag"] != "latest"
    if environment == "production":
        assert values["image"]["digest"] == "sha256:" + "0" * 64
    else:
        assert not values["image"]["digest"]
    assert values["application"]["version"].endswith("-placeholder")
    assert values["application"]["releaseId"].endswith("-git-placeholder")
    assert values["delivery"]["experiment"]["enabled"] is (environment == "staging")

    rendered = [
        resource
        for resource in yaml.safe_load_all((renders / f"{environment}.yaml").read_text(encoding="utf-8"))
        if resource
    ]
    assert sorted(resource["kind"] for resource in rendered) == [
        "PodMonitor", "Rollout", "Service", "Service", "VirtualService"
    ]
    assert all(resource["metadata"].get("namespace") is None for resource in rendered)
    rollout = next(resource for resource in rendered if resource["kind"] == "Rollout")
    rendered_image = rollout["spec"]["template"]["spec"]["containers"][0]["image"]
    if environment == "production":
        assert rendered_image == values["image"]["repository"] + "@" + values["image"]["digest"]
        assert ":production-placeholder" not in rendered_image

for path in gitops.rglob("*.yaml"):
    documents = [resource for resource in yaml.safe_load_all(path.read_text(encoding="utf-8")) if resource]
    for resource in documents:
        assert resource.get("kind") not in {
            "AnalysisRun", "Experiment", "ReplicaSet", "Deployment",
            "CustomResourceDefinition", "ClusterRole", "ClusterRoleBinding",
            "Namespace",
        }

sensitive_fragments = {
    "password", "token", "privatekey", "clientsecret", "accesskey", "kubeconfig"
}
def check_keys(value):
    if isinstance(value, dict):
        for key, nested in value.items():
            normalized = str(key).lower().replace("_", "").replace("-", "")
            assert not any(fragment in normalized for fragment in sensitive_fragments), key
            check_keys(nested)
    elif isinstance(value, list):
        for nested in value:
            check_keys(nested)
for path in gitops.rglob("*.yaml"):
    for document in yaml.safe_load_all(path.read_text(encoding="utf-8")):
        if document:
            check_keys(document)

if len(sys.argv) == 8:
    import jsonschema

    with open(sys.argv[7], encoding="utf-8") as stream:
        crds = [document for document in yaml.safe_load_all(stream) if document]

    def schema(name):
        crd = next(
            resource for resource in crds
            if resource.get("kind") == "CustomResourceDefinition"
            and resource["metadata"]["name"] == name
        )
        version = next(item for item in crd["spec"]["versions"] if item["name"] == "v1alpha1")
        return version["schema"]["openAPIV3Schema"]

    jsonschema.Draft7Validator(schema("appprojects.argoproj.io")).validate(project)
    jsonschema.Draft7Validator(schema("applicationsets.argoproj.io")).validate(appset)
    application_schema = schema("applications.argoproj.io")
    for application in applications:
        jsonschema.Draft7Validator(application_schema).validate(application)
PY

if [[ -n "${crd_manifest}" ]]; then
  echo "GitOps desired-state and pinned Argo CD CRD validation passed."
else
  echo "GitOps desired-state and environment render validation passed."
fi
