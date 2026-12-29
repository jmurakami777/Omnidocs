`unrar`: unchanged source files of UnRAR 7.30 beta 2 by Alexander Roshal (licence: `unrar/license.txt`), taken from the folder `Libraries/unrar` of https://github.com/abbeycode/UnrarKit, commit `20b280e062395b559097e734d3af3500e5b78da9` of UnrarKit 2.11.0-beta2. The files that only the RAR program itself needs were already left out there. Git stores all of them with the line ends of Unix.

To update, replace the whole folder and compare the list in `Package.swift`: some `.cpp` files are included by others and must not be built on their own.

Ours: `include/CUnrar.h` and `CUnrar.cpp`, a small C interface for Swift. It changes two things without editing the files of UnRAR:

- Errors are kept per thread, not in one global object, so several archives can be read at the same time. The idea comes from UnrarKit.
- Names in an unknown encoding arrive as bytes. UnRAR would take them for UTF-8.

The licence forbids using this source code to create RAR files.
