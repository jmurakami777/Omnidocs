"""Turn compiler and test output into GitHub annotations, which can be read without signing in."""
import re
import sys

LIMIT = 10  # GitHub shows ten annotations of one kind per step.


def main():
    lines = [re.sub(r"\x1b\[[0-9;]*m", "", line).strip() for line in sys.stdin]
    lines = [re.sub(r"^.*?/(?=(App|Packages)/)", "", line) for line in lines if line]
    size = -(-len(lines) // LIMIT) or 1
    for start in range(0, len(lines), size):
        # %0A is a line break inside one annotation.
        print("::error::" + "%0A".join(lines[start:start + size]).replace("::", ": :"))


if __name__ == "__main__":
    main()
