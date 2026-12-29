#!/bin/sh
# Put the commit in front of every file name in a folder, and list the files in "<commit>-files.txt".
# A trial result replaces the one before, and for a while GitHub still serves the old file under the old name.
set -e
cd "$1"
COMMIT=$(printf %.7s "$GITHUB_SHA")
for FILE in *; do mv "$FILE" "$COMMIT-$FILE"; done
ls > "$COMMIT-files.txt"
