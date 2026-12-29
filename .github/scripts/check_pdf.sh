#!/bin/bash
# Opens the PDF that our tests protected with other tools, so that the proof does not rest on our own reader.
# check_pdf.sh <folder with aes256.pdf>
set -euo pipefail
export LC_ALL=${LC_ALL:-C.UTF-8}
cd "$1"
PASSWORD="Açar 열쇠"

# Poppler shares no code with qpdf.
pdfinfo -upw "$PASSWORD" aes256.pdf | tee pdfinfo.txt
grep -qE "^Encrypted: +yes \(print:yes copy:no change:no addNotes:no algorithm:AES-256\)" pdfinfo.txt
test "$(pdftotext -upw "$PASSWORD" aes256.pdf - | head -1)" = "Hello from OmniDocs"
qpdf --password="$PASSWORD" --show-encryption aes256.pdf
qpdf --password="$PASSWORD" --check aes256.pdf

for WRONG in "" wrong; do
  if pdfinfo -upw "$WRONG" aes256.pdf > /dev/null 2>&1; then
    echo "::error::Poppler accepted the password '$WRONG'"
    exit 1
  fi
done
