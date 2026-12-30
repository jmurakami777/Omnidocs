#!/bin/bash
# Opens the PDF files that our tests wrote with other tools, so that the proof does not rest on our own reader.
# check_pdf.sh <folder>
set -euo pipefail
export LC_ALL=${LC_ALL:-C.UTF-8}
cd "$1"
PASSWORD="Açar 열쇠"

# Protection. Poppler shares no code with qpdf.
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

# Changes. The pictures are for people.
for NAME in filled flat merged shorter; do
  qpdf --check "$NAME.pdf"
  pdftoppm -r 60 -png "$NAME.pdf" "$NAME"
done
pdftotext -layout flat.pdf - | tee flat.txt
grep -q "Aman Amanow" flat.txt
grep -q "30.12.2026" flat.txt
test "$(pdfinfo merged.pdf | awk '/^Pages:/ {print $2}')" = 6
test "$(pdfinfo shorter.pdf | awk '/^Pages:/ {print $2}')" = 2
if pdftotext shorter.pdf - | grep -q "Second page"; then
  echo "::error::A deleted page can still be read"
  exit 1
fi
