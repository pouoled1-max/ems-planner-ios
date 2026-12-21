#!/usr/bin/env bash
# Prints the id of an available iPhone simulator, newest iOS first.
xcrun simctl list devices available -j | python3 -c '
import json, re, sys
found = []
for rt, ds in json.load(sys.stdin)["devices"].items():
    m = re.search(r"iOS-(\d+)-(\d+)", rt)
    if not m: continue
    for d in ds:
        if re.fullmatch(r"iPhone \d+( Pro)?", d["name"]): found.append((int(m[1]), int(m[2]), d["name"], d["udid"]))
print(max(found)[3])'
