#!/usr/bin/env python3
import json
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    dashboard = json.load(source)
assert dashboard.get("uid") == "progressive-delivery"
assert len(dashboard.get("panels", [])) == 9
assert len(dashboard.get("templating", {}).get("list", [])) == 3
