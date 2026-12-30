# OmniDocs - instructions for Claude

Offline-first iPhone and iPad app to open, edit, convert and export Word, Excel, PowerPoint, PDF, form and archive files.

Target: iOS 18.0 and later, iPhone and iPad, with Stage Manager, several windows and Apple Pencil.

Status: phase 1 is complete in the iOS 18.6 simulator (milestones 1.1 to 1.6, 30 December 2026). Not tested on a real device yet. Next: phase 2, PDF.

- Phases, dependencies, acceptance tests: [docs/ROADMAP.md](docs/ROADMAP.md)
- File types, permissions, entitlements: [docs/INFO-PLIST.md](docs/INFO-PLIST.md)

## Working protocol

1. One phase at a time, and only after the user approves it. Inside a phase, one milestone at a time.
2. A milestone is done when its tests pass on the build machine, there are no compiler warnings in our own code, and the acceptance points in the roadmap are checked. Report failures with the output.
3. Never report "works on the phone" from a simulator result. Say which of the two it was.
4. A gate (marked GATE in the roadmap) comes before the work that depends on it. If a gate fails, stop and present the fallback.

## Where things run

The development PC runs Windows: no Xcode and no Swift toolchain. `xcodebuild` runs only on GitHub's Macs.

| What                                                  | Where                    | Speed                 |
| ----------------------------------------------------- | ------------------------ | --------------------- |
| Core targets (parsers, formulas, OOXML), file storage | Linux job, `swift test`  | first answer          |
| Apple targets, app, simulator tests                   | Mac job, `xcodebuild`    | slow, Macs are scarce |
| Touch, Pencil, AirPlay, "Open in"                     | real device, by the user | by hand               |

- Work in progress: a push to a branch runs only what its name asks for. The next push to the same branch stops a running build.

  | Branch                   | What runs                                                                 |
  | ------------------------ | ------------------------------------------------------------------------- |
  | `try/<name>`             | the Linux tests                                                           |
  | `mac/<name>`             | the Linux tests and all tests on one Mac, without an app for the phone    |
  | `unit/<name>`            | all tests on a Mac except the screen tests                                |
  | `unit/<target>`          | the tests of one target, such as `unit/PDFEngineTests`                    |
  | `unit/<target>/<group>`  | one group of tests, such as `unit/ArchiveEngineTests/ZipTests`            |
  | `ui/<class>`             | the screen tests of one class, on an iPhone and an iPad                   |
  | `ui/<class>/<test>`      | one screen test, four times on each device, for something that rarely fails |

  Several names can stand in one branch, with a dot between them: `ui/WordUITests.FormUITests`.

- The Linux tests also build everything with Swift 6.2, the compiler in Xcode 26.3. It refuses some code that newer ones accept.
- Results of these trials: the pre-releases `linux-<branch>` and `trial-<branch>`, with `-` instead of `/`. A push to `main` removes those that are older than a day.
- GitHub allows 60 interface calls per hour without signing in. `git ls-remote --tags` shows when a result is published, and downloads from a release do not count.
- Every push of code: images `macos-15` and `macos-15-intel`, Xcode 26.3, iOS 18.6 simulator. Both try, the first good result is enough. This is the lowest iOS we can test and the build that ships. 18.0 itself is compiled for, not tested. A commit that changes only documents says `[skip ci]`, except for `THIRD-PARTY.md`, which is part of the app.
- Every finished milestone: push a tag such as `milestone-1.2`. It starts the `xcode-27` image with Xcode 27.2 and the iOS 27.2 simulator. GitHub drops a job when no Mac is free for 15 minutes, so it tries up to three times. Judge by the job that ran: the run as a whole can show "cancelled" although a later try passed.
- Results of every Mac build: a pre-release in the repository with logs, test list, coverage and the unsigned IPA. Readable without signing in.
- Select the Xcode version explicitly in the job. The default on `macos-15` is 16.4, which is too old for our dependencies.
- Install on the phone: unsigned IPA from the Mac job, signed with Sideloadly.

## Commands

Linux job:

```bash
swift test --package-path Packages/ArchiveEngine --enable-code-coverage
swift test --package-path Packages/CoreStorage --enable-code-coverage
swift test --package-path Packages/TextCore --enable-code-coverage
swift test --enable-code-coverage   # the logic of the screens, see Package.swift in the root
```

Mac job. Do not use `swift test` here: the Apple targets import UIKit and do not build for macOS.

```bash
xcodegen generate

# all tests
xcodebuild test -project OmniDocs.xcodeproj -scheme OmniDocs \
  -destination "id=$DEVICE" -derivedDataPath build-test \
  -resultBundlePath result.xcresult CODE_SIGNING_ALLOWED=NO

# one package
xcodebuild test -project OmniDocs.xcodeproj -scheme OmniDocs \
  -destination "id=$DEVICE" -only-testing:ArchiveEngineTests CODE_SIGNING_ALLOWED=NO

# app for the phone, unsigned
xcodebuild build -project OmniDocs.xcodeproj -scheme OmniDocs -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO
```

All of these ran in milestone 1.1, except "one package", which has not run yet. `-only-testing` needs the package test targets in the scheme. The exact steps are in `.github/workflows/mac.yml`.

`$DEVICE` is the id of a simulator the job creates. Run the UI tests on one iPhone and one iPad.

## Folder structure

```text
omnidocs/
  CLAUDE.md
  project.yml                 XcodeGen input. OmniDocs.xcodeproj is generated and git-ignored
  docs/
  Package.swift               builds only the folders `Models` of the app, for the Linux tests
  App/
    OmniDocsApp.swift         entry point, scenes, dependency wiring
    Info.plist                written by XcodeGen from project.yml
    Features/                 one folder per screen group: views, and their models in `Models`
      FileHub/  Archive/  PDF/  Word/  Sheet/  Slides/  Forms/  Convert/
    Shared/                   design tokens, reusable views, models that several screens use
    Resources/Editor/         the page of the Word editor (offline), made from `Web`
  Packages/
    TextCore/  CoreStorage/  ArchiveEngine/  PDFEngine/
    OfficeEngine/  FormsEngine/
                              sample files: <package>/Tests/<target>/Samples/ or Files/, own or freely licensed only
  Web/                        libraries of the Word editor with their lock file, and its tests (Node)
  THIRD-PARTY.md              licence texts, bundled in the app
  .github/workflows/          build.yml (Linux, when to build), mac.yml (one Mac)
  .github/scripts/            checks of test results and coverage
```

Never edit `.pbxproj`. To add a file, put it in the right folder; to add a target or package, change `project.yml` or `Package.swift`.

## Packages

Each package has a Core target (Foundation only, runs on Linux) and, where needed, an Apple target.

| Package          | Core target                                                               | Apple target                                                                | May import                 |
| ---------------- | ------------------------------------------------------------------------- | --------------------------------------------------------------------------- | -------------------------- |
| TextCore         | `TextCore`: text files in old and new encodings                           | -                                                                           | -                          |
| CoreStorage      | `StorageCore`: protocol `FileLibrary`, folders, names, sort, filter, trash, search | `CoreStorage`: GRDB database, full-text index, bookmarks, file coordination | TextCore                   |
| ArchiveEngine    | `ArchiveCore`: entry tree, path safety, size limits, RAR volume names     | `ArchiveEngine`: minizip-ng, UnRAR                                          | TextCore                   |
| PDFEngine        | `PDFCore`: page ranges, changes, form fields. `PDFWriting`: writes every change with qpdf | `PDFEngine`: PDFKit, Vision, PencilKit                      | TextCore                   |
| OfficeEngine     | `OOXMLCore`: container and XML. `WordCore`, `SheetCore` (also `.xls`), `SlideCore`. `FormulaCore`: calculation | -                                      | -                          |
| FormsEngine      | `FormsCore`: form schema, validation, responses                           | -                                                                           | OfficeEngine (`SheetCore`) |

- Engines never import SwiftUI views from the app, and never import each other except as listed.
- Views talk to view models, view models to protocols, and only `OmniDocsApp.swift` names concrete types.
- The converters are in the app (`Features/Convert`), because they draw with the same views as the screens. What needs Apple's frameworks stands behind `OfficeTools`, so that Linux tests the rest.
- PDF form fields live in PDFEngine, because PDFKit owns them. The form builder lives in FormsEngine.
- Apple targets are declared inside `#if os(macOS)` in `Package.swift`, so Linux never sees them. Exceptions: `CoreStorage` and `ArchiveEngine` also build and run on Linux; their Apple parts stand inside `#if canImport(Darwin)`.
- Logic of a screen goes into the folder `Models` of its feature and imports no Apple framework, so that Linux can test it.

## Coding rules

- SwiftUI first. UIKit only through `UIViewRepresentable` or `UIViewControllerRepresentable`, for `PDFView`, `PKCanvasView`, `WKWebView`, the document picker and Quick Look. Two exceptions draw themselves: the spreadsheet grid (tiles in a `UIScrollView`), because SwiftUI cannot freeze panes and scroll 100,000 cells well, and the canvas of a slide, because screen, thumbnails, presenter and PDF share one renderer.
- MVVM with Clean Architecture boundaries, as in the package table above.
- Swift 6 language mode, strict concurrency, tools version 6.2 or later.
- No `!` and no `as!` without a comment directly above that starts with `// SAFETY:` and says why it cannot fail. No `try!`. Same rule for `@unchecked Sendable` and `nonisolated(unsafe)`.
- File access, parsing, compression and rendering run off the main actor. One `actor` owns each open document or archive. `PDFDocument` and Objective-C handles never leave the actor or the main-actor view that owns them; pass `Sendable` value types across.
- Long work reports progress and checks `Task.isCancelled` at every entry, page or block of rows. A cancelled job leaves no partial file behind.
- Write to a temporary file, then replace the original with `NSFileCoordinator`. Never write into the original.
- Typed errors per package, with a message a user understands. No empty `catch`.
- Value types by default. Files under 400 lines, 800 at most. Functions under 50 lines.
- No comments that repeat the code. No debug prints; use `Logger`, never with file contents or passwords.

## Rules that protect the user's documents

1. **Keep what we do not understand.** An Office file is edited in place: unknown parts, elements and attributes are written back unchanged. Never rebuild a file from our own model only.
2. **Say what is not shown.** SmartArt, macros, tracked changes and similar get a visible placeholder and a note, not silence.
3. **Unknown formulas keep their formula and the last value from the file.** Never overwrite them with an error or a zero.
4. **Redaction removes content.** The affected page is rebuilt as an image without the hidden text. A black box over live text is a bug.
5. **Encryption is proven, not assumed.** Tests read the encryption entry in the saved file. If AES-256 was not written, saving fails with an error.

## Rules of the file storage

- Tags and favourites hang on the path of a file. Every change to a file goes through `Library`, which moves its tags along.
- Never delete an original before its copy is complete: same names and sizes on every level, and no stand-ins for files that are still in the cloud.
- Compare real locations, not paths: a folder can be reached through the workspace and through an outside place at once.
- Before removing the tags of a missing file, scan twice. Another app may be in the middle of moving it.
- The trash keeps files until the user deletes them.

## Untrusted input

Every opened file is hostile until proven otherwise.

- Archives: reject absolute paths, `..`, and links that leave the target folder. Limit entry count, total size and compression ratio; ask the user above the limit.
- XML: no external entities, limits on depth and size.
- Web editor: no network access, strict content policy, scripts only from the app bundle. Pasted HTML is cleaned.
- Passwords stay in memory for the open document only.

## Tests

- Swift Testing (`@Test`, `#expect`). UI tests use XCTest, because Swift Testing does not cover them.
- A screen test finds things by identifier, because an iPad shows the sidebar behind a sheet, with buttons of the same name. It waits with `waitUntil` or `tap`, never for a fixed time.
- When the app does not come to rest during a screen test, `watch_app.sh` writes down what the Mac and the app are busy with (`hang-*.txt`).
- Write the test first for every parser, formula function and archive operation. At least 80% coverage in Core targets.
- Round trip for every Office format: open, change one thing, save, reopen; every untouched part must be byte-identical or equal as XML.
- Each fixed bug gets a test, and a sample file in the `Samples` folder of the package where a file is needed. SwiftPM bundles only files inside the package.
- Include Turkmen, Russian and Korean text and file names in tests of every format.
- Never add the user's own documents. The repository is public, so everything in it is public. Files made with Office hold the name of the person, paths and the printer: clean them first. `check_samples.py` looks for that in every build.

## Dependencies

Pinned by commit in `Package.swift`, because a tag can be moved and the generated project has no place for a committed `Package.resolved`. A new dependency needs the user's approval. Licence texts go into `THIRD-PARTY.md`, which is bundled in the app and shown under Acknowledgements; UnRAR's licence paragraph 2 must be included in full, and its code may not be used to create RAR files.
