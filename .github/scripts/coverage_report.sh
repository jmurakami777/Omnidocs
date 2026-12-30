#!/usr/bin/env bash
# Writes one coverage report about all test bundles of a package. The report of Swift 6.4 knows only one of them.
# coverage_report.sh <the report that "swift test" has written> <the new report>
set -euo pipefail

FOLDER=$(dirname "$1")
TOOLS=$(dirname "$(readlink -f "$(command -v swift)")")

OBJECTS=()
while IFS= read -r FILE; do
  # Only what was built for measuring has this section.
  if readelf --sections --wide "$FILE" 2> /dev/null | grep -q __llvm_covmap; then
    echo "Measured: ${FILE##*/}"
    OBJECTS+=(-object "$FILE")
  fi
done < <(find "$FOLDER/.." -maxdepth 2 -type f ! -name "*.o" ! -name "*.swiftmodule" -size +16k)

if [ ${#OBJECTS[@]} -eq 0 ]; then
  echo "::warning::no test bundle with coverage data next to $FOLDER"
  cp "$1" "$2"
else
  "$TOOLS/llvm-cov" export -summary-only -instr-profile "$FOLDER/default.profdata" "${OBJECTS[@]}" > "$2"
fi
