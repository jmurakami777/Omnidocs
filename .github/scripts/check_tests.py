"""List the results in test reports of Xcode. Fails when a test group is missing or a test did not pass.

check_tests.py <report.json> [<report of the second try.json>] [<name of a test that must have run> ...]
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
    "printsAFileOfWord",
    "testChangesAText",
    "testMakesAForm",
    "testCalculatesWhatIsTyped",
    "testWritesOnASlide",
    "testShowsThePresentation",
    "testConvertsOfficeFiles",
    "printsASheet",
    "printsSlides",
    "scrollsThroughAHundredThousandCells",
    "testScreensAreAccessible",
]


def test_cases(node):
    if node.get("nodeType") == "Test Case":
        yield node.get("name", ""), node.get("result", "unknown")
        return
    for child in node.get("children", []):
        yield from test_cases(child)


def results_of(path):
    with open(path, encoding="utf-8") as file:
        report = json.load(file)
    return [case for node in report.get("testNodes", []) for case in test_cases(node)]


def main(paths, required):
    results = [case for path in paths for case in results_of(path)]
    if len(paths) > 1:
        # Apple's tool did not start the first time. That is why there is a second report.
        results = [case for case in results if "-Runner" not in case[0] or "encountered an error" not in case[0]]
    for name, result in results:
        print(f"{result}: {name}")

    passed = [name for name, result in results if result == "Passed"]
    missing = [name for name in required if not any(case.startswith(name) for case in passed)]
    for name in missing:
        print(f"::error::{name} did not run or did not pass")
    print(f"::notice::{len(passed)} of {len(results)} tests passed")
    return 1 if missing or len(passed) != len(results) else 0


if __name__ == "__main__":
    arguments = sys.argv[1:]
    reports = [argument for argument in arguments if argument.endswith(".json")]
    sys.exit(main(reports, [name for name in arguments if name not in reports] or REQUIRED))
