"""Print the line coverage of each target of a package. Fails below the given minimum.

check_coverage.py <report> <folder of the package> <minimum in percent>
"""
import json
import os
import re
import sys


def lines_per_target(report, package):
    totals = {}
    for file in report["data"][0]["files"]:
        # Other packages are measured by their own tests.
        match = re.match(r"Sources/([^/]+)/|(App)/(?!Tests/)", os.path.relpath(file["filename"], package))
        if not match:
            continue
        target = match[1] or match[2]
        covered, count = totals.get(target, (0, 0))
        lines = file["summary"]["lines"]
        totals[target] = (covered + lines["covered"], count + lines["count"])
    return totals


def main(path, package, minimum):
    with open(path, encoding="utf-8") as file:
        totals = lines_per_target(json.load(file), package)
    if not totals:
        print("::error::the coverage report names no target")
        return 1

    is_enough = True
    for target, (covered, count) in sorted(totals.items()):
        percent = 100 * covered / count
        is_enough = is_enough and percent >= minimum
        level = "notice" if percent >= minimum else "error"
        print(f"::{level}::{target}: {percent:.1f}% of {count} lines covered, minimum {minimum:.0f}%")
    return 0 if is_enough else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2], float(sys.argv[3])))
