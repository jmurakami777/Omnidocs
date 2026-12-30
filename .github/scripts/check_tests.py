"""List the results in a test report of Xcode. Fails when a test group is missing or a test did not pass.

check_tests.py <report> [<name of a test that must have run> ...]
"""
import json
import sys

# One test from each group. Without this check a run that skips a package looks like a success.
REQUIRED = [
    "systemKnowsTheType",
    "testShowsTheFiles",
    "opensFoldersAndFiles",
    "staysInsideTheTargetFolder",
    "protectsWithAES256",
    "joinsAllPartsOfAnArchive",
    "neverOverwritesAFile",
    "remembersAFolderOutside",
    "findsNamesAndTexts",
    "readsOldEncodings",
    "protectsPDFWithAES256",
    "limitsNeedAPasswordOfTheirOwn",
    "overlaysFitTurnedAndCroppedPages",
    "testReadsAPDF",
    "testBlacksOut",
]


def test_cases(node):
    if node.get("nodeType") == "Test Case":
        yield node.get("name", ""), node.get("result", "unknown")
        return
    for child in node.get("children", []):
        yield from test_cases(child)


def main(path, required):
    with open(path, encoding="utf-8") as file:
        report = json.load(file)
    results = [case for node in report.get("testNodes", []) for case in test_cases(node)]
    for name, result in results:
        print(f"{result}: {name}")

    passed = [name for name, result in results if result == "Passed"]
    missing = [name for name in required if not any(case.startswith(name) for case in passed)]
    for name in missing:
        print(f"::error::{name} did not run or did not pass")
    print(f"::notice::{len(passed)} of {len(results)} tests passed")
    return 1 if missing or len(passed) != len(results) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2:] or REQUIRED))
