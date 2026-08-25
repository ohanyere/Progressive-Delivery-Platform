#!/usr/bin/env python3
from pathlib import Path
import sys
import yaml

root = Path(sys.argv[1])
expected = {"dev": (100, 0), "staging": (50, 50), "production": (10, 90)}
documents = {}
for environment, weights in expected.items():
    document = yaml.safe_load((root / f"{environment}.yaml").read_text())
    assert document["environment"] == environment
    flags = document["flags"]
    assert set(flags) == {"demo-response-v2", "demo-enhancement-enabled"}
    for flag in flags.values():
        assert flag["state"] == "ENABLED"
        assert flag["variants"] == {"on": True, "off": False}
        assert flag["defaultVariant"] == "off"
    fractional = flags["demo-response-v2"]["targeting"]["if"][1]["fractional"]
    assert fractional[0] == {"var": "targetingKey"}
    assert tuple(item[1] for item in fractional[1:]) == weights
    assert flags["demo-response-v2"]["targeting"]["if"][2] == "off"
    documents[environment] = document
assert documents["dev"] != documents["staging"] != documents["production"]

catalog = yaml.safe_load((root / "catalog.yaml").read_text())["flags"]
assert set(catalog) == set(documents["dev"]["flags"])
for metadata in catalog.values():
    assert metadata["owner"] and metadata["description"] and metadata["type"] == "boolean"
    assert metadata["created"] and metadata["reviewBy"] and metadata["permanent"] is False
