#!/usr/bin/env python3
"""Creates a simulator for a Store scenes set and prints its UDID.

Usage: create-store-simulator.py PATTERN NAME

PATTERN is the set's "simulator" regular expression from distribution/app-store/frames/spec.json, such as
"^iPhone \\d+ Pro Max$". The newest iOS runtime that offers a matching device type wins, then the newest matching
device type on it. Adapted from spoonjoy/spoonjoy-apple .github/scripts/create-newest-simulator.py.
"""
import json
import re
import subprocess
import sys


def version(text):
    return [int(part) for part in re.findall(r"\d+", text)]


def pick(pattern, listing):
    matching = lambda t: re.search(pattern, t["name"]) is not None
    runtimes = [r for r in listing["runtimes"]
                if r["platform"] == "iOS" and r["isAvailable"] and any(matching(t) for t in r.get("supportedDeviceTypes", []))]
    if not runtimes:
        raise SystemExit(f"No available iOS runtime offers a device type matching {pattern}.")
    runtime = max(runtimes, key=lambda r: version(r["version"]))
    device_type = max((t for t in runtime["supportedDeviceTypes"] if matching(t)), key=lambda t: version(t["name"]))
    return runtime, device_type


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    pattern, name = sys.argv[1], sys.argv[2]
    listing = json.loads(subprocess.run(["xcrun", "simctl", "list", "--json"], check=True, capture_output=True, text=True,
                                        timeout=120).stdout)
    runtime, device_type = pick(pattern, listing)
    print(f"{device_type['name']} on iOS {runtime['version']}", file=sys.stderr)
    udid = subprocess.run(["xcrun", "simctl", "create", name, device_type["identifier"], runtime["identifier"]],
                          check=True, capture_output=True, text=True, timeout=120).stdout.strip()
    print(udid)


if __name__ == "__main__":
    main()
