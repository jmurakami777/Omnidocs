"""Print the line coverage of each target in a Swift coverage report. Fails below the given minimum."""
import json
import re
import sys


def lines_per_target(report):
    totals = {}
    for file in report["data"][0]["files"]:
        match = re.search(r"/Sources/([^/]+)/|/(App)/(?!Tests/)", file["filename"])
        if not match:
            continue
        target = match[1] or match[2]
        covered, count = totals.get(target, (0, 0))
        lines = file["summary"]["lines"]
        totals[target] = (covered + lines["covered"], count + lines["count"])
    return totals


def main(path, minimum):
    with open(path, encoding="utf-8") as file:
        totals = lines_per_target(json.load(file))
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
    sys.exit(main(sys.argv[1], float(sys.argv[2])))
