#!/bin/bash
# Opens the ZIP files that our tests wrote with other tools, so that the proof does not rest on our own reader.
# check_zip.sh <folder with aes256.zip and plain.zip>
set -euo pipefail
export LC_ALL=${LC_ALL:-en_US.UTF-8}
cd "$1"
{
  7z l -slt -ppassword aes256.zip
  7z t -ppassword aes256.zip
  rm -rf unpacked && 7z x -ppassword -ounpacked aes256.zip
  unzip -t plain.zip
  python3 -m zipfile -t plain.zip
} | tee 7zip.txt

test "$(grep -c '^Method = AES-256' 7zip.txt)" = 3
if 7z t -pwrong aes256.zip > /dev/null 2>&1; then
  echo "::error::7-Zip accepted a wrong password"
  exit 1
fi
for NAME in "Türkmençe/çözgüt.txt" "Документы/справка.txt" "문서/보고서.txt"; do
  test -s "unpacked/$NAME" || { echo "::error::7-Zip did not find $NAME"; exit 1; }
done
rm -r unpacked
