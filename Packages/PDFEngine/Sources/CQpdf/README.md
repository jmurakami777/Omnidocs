`qpdf`: unchanged source files of qpdf 12.4.4 (https://github.com/qpdf/qpdf, tag `v12.4.4`, commit `007cd91a12f33407b403da68f8610afaf9eefca5`), the folders `include` and `libqpdf` without the build files. Licence: `qpdf/LICENSE.txt` and `qpdf/NOTICE.md`.

To update, replace both folders and compare the list in `Package.swift` with `libqpdf/CMakeLists.txt` of the new version. The archive of the release has a published checksum.

Ours:

- `include/CQpdf.h` and the C++ files next to this one, a small C interface for Swift. qpdf has one, too, but it can neither stop nor keep the passwords of a file.
  - `Protection.cpp`: passwords and rights.
  - `Description.cpp`: what the app can change in a file. `Texts.cpp`: every text outside of the pages.
  - `Changing.cpp`: writes a changed copy, with `Pages.cpp`, `OnePage.cpp`, `Bookmarks.cpp`, `Fields.cpp`, `Unused.cpp` and `Merging.cpp` for the parts of it.
- `config`: the settings that CMake would find out, and the few names of the JPEG library that qpdf mentions.
- `NoJPEG.cpp` instead of `Pl_DCT.cc`: qpdf copies pictures as they are, so no JPEG library is needed.
