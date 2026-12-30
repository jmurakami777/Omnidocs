"""Office writes names, paths and printers into its files. The repository is public, so no sample may keep them."""

import re
import struct
import subprocess
import sys
import zipfile

NEUTRAL = {"", "OmniDocs", "OmniDocs Test"}
PATHS = re.compile(rb"[A-Za-z]:\\\\?Users|/Users/|absPath|\\\\\\\\[A-Za-z0-9]")
NAMES = re.compile(r"<(?:dc:creator|cp:lastModifiedBy|Manager|Company)[^>]*>([^<]*)<|(?:author|userId)=\"([^\"]*)\"|<author>([^<]*)<")


def new_format(path):
    with zipfile.ZipFile(path) as package:
        for name in package.namelist():
            data = package.read(name)
            if PATHS.search(data):
                yield f"{name} holds a path"
            if "printerSettings" in name:
                yield f"{name} is not wanted"
            if name.endswith(".xml"):
                for match in NAMES.finditer(data.decode("utf-8", "replace")):
                    found = next((group for group in match.groups() if group is not None), "")
                    if found not in NEUTRAL:
                        yield f"{name} names a person or a company"


def records(data):
    """The records of the workbook in a file from before 2007."""
    number16 = lambda source, place: struct.unpack_from("<H", source, place)[0]
    number32 = lambda source, place: struct.unpack_from("<I", source, place)[0]
    size, table = 1 << number16(data, 30), []
    for index in range(109):
        sector = number32(data, 76 + 4 * index)
        if sector < 0xFFFFFFFA:
            table += struct.unpack(f"<{size // 4}I", data[(sector + 1) * size:(sector + 2) * size])

    def chain(sector):
        content = b""
        while sector < 0xFFFFFFFA:
            content += data[(sector + 1) * size:(sector + 2) * size]
            sector = table[sector]
        return content

    entries = chain(number32(data, 48))
    for place in range(0, len(entries), 128):
        length = max(number16(entries, place + 64) - 2, 0)
        if entries[place:place + length].decode("utf-16le") in ("Workbook", "Book"):
            stream, place = chain(number32(entries, place + 116)), 0
            while place + 4 <= len(stream):
                kind, length = number16(stream, place), number16(stream, place + 2)
                yield kind, stream[place + 4:place + 4 + length]
                place += 4 + length
            return


def old_format(path):
    with open(path, "rb") as file:
        data = file.read()
    is_locked = False
    for kind, content in records(data):
        is_locked = is_locked or kind == 0x2F
        if kind == 0x4D and any(content):
            yield "it holds the settings of a printer"
        if kind == 0x5C and not is_locked and content[3:].strip(b" \0"):
            yield "it names the person who saved it"


def main():
    files = subprocess.run(["git", "ls-files", "-z"], capture_output=True, check=True).stdout.decode().split("\0")
    problems, count = [], 0
    for path in files:
        ending = path.rsplit(".", 1)[-1].lower()
        check = new_format if ending in ("docx", "xlsx", "pptx") else old_format if ending == "xls" else None
        if ending in ("doc", "ppt"):
            problems.append(f"{path}: this check cannot look into it")
        if check:
            count += 1
            problems += [f"{path}: {problem}" for problem in check(path)]
    for problem in problems:
        print(f"::error::{problem}")
    print(f"{count} Office files looked at, {len(problems)} problems")
    sys.exit(1 if problems else 0)


main()
