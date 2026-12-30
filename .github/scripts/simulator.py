"""Print the identifier of a simulator: simulator.py <iOS version> <model, or how its name begins>"""
import json
import subprocess
import sys


def main(version, model):
    listing = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "-j"], capture_output=True, text=True, check=True
    )
    runtime = "iOS-" + version.replace(".", "-")
    devices = [
        device
        for name, group in json.loads(listing.stdout)["devices"].items() if name.endswith(runtime)
        for device in group if device["name"].startswith(model)
    ]
    # "iPhone 16" must not become "iPhone 16 Pro".
    devices.sort(key=lambda device: len(device["name"]))
    if not devices:
        sys.exit(f"no simulator {model} with iOS {version}")
    print(devices[0]["udid"])


if __name__ == "__main__":
    main(*sys.argv[1:])
