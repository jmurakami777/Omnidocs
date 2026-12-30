# OmniDocs roadmap

Status: phase 1 passed in the simulator. Phases 2 to 5 are written; their screens are being tested in the simulator. Nothing has been tested on a real device yet. Facts checked on 29 December 2026.

## 1. What to expect

This is a suite that commercial vendors build with teams. The plan is realistic if "full" means the features in the list below, not "looks exactly like Microsoft Office".

- **Strong:** archives, PDF, spreadsheets, forms, CSV. Good system frameworks or a clear file format.
- **Good, with limits:** Word and PowerPoint. Text, tables, images, lists, shapes and themes are editable. Complex files keep everything inside, but may look different from Office.
- **View only:** `.doc`, `.xls`, `.ppt`. No free Swift library writes them. They can be viewed, saved as PDF, and `.xls` can be imported into `.xlsx`.
- **Not offline:** Microsoft Forms.

## 2. Where the brief needs a correction

| The brief says | What I found | Consequence |
|---|---|---|
| ZIPFoundation for ZIP | no encryption; the request is still open | used for Office files only, minizip-ng for the archive manager |
| UnrarKit or libarchive for RAR | libarchive cannot decrypt RAR; Unrar.swift has no multi-part support; UnrarKit can block for ever on a missing part and does not build on Linux | the UnRAR source itself, with a small wrapper of our own (since milestone 1.5) |
| CoreXLSX | read-only, last change March 2024 | not used |
| libxls for `.xls` | C code for untrusted files; it stops at the first chart inside a sheet and refuses files with some joined cells | a small reader in Swift of our own, tested with files from Excel 16 in the formats of 1995 and 1997 |
| SwiftDocX | I found no such library. DocX (shinjukunian) only writes | own Word code |
| XMLCoder | turns XML into fixed types, so unknown parts would be lost | own small XML tree |
| PDFKit for AES-256 | offers passwords, but no choice of cipher; a developer reports changing results between iOS versions | qpdf writes the encryption |
| "Pure Swift" Word editor | text tables for iOS appear to be public only since iOS 27: two independent developer sources say so, Apple's page says 6.0 | offline web editor |
| UIKit only where the framework requires it | SwiftUI has no grid with frozen panes for very large tables, and no canvas that also draws into a PDF with exact text | two exceptions: the grid for Excel and the canvas for slides |
| OAuth for Microsoft Forms | Microsoft has no supported interface for submitting answers | sign-in and submission happen in the web page |
| `UIDocumentBrowserViewController` | it wants to be the app's main screen and has no tags, trash or text search | own hub plus the system file picker |
| Forms export to `.xlsx` in phase 3 | the Excel engine comes in phase 4 | a small table writer moves into phase 3 |

## 3. Dependencies

| Library | Version | Licence | Used for | Risk |
|---|---|---|---|---|
| [GRDB](https://github.com/groue/GRDB.swift) | 7.12.1 | MIT | file database, full-text search | low |
| [minizip-ng](https://github.com/zlib-ng/minizip-ng) | commit `e98091124cc1` (2026-12-25) | zlib | ZIP: list, extract one file, AES-256, levels | medium: C code, our own thin wrapper. Release 4.2.2 does not notice changed AES files and can overflow memory; move to the next release |
| [UnRAR](https://www.rarlab.com/rar_add.htm) | 7.30 beta 2 | UnRAR | RAR | medium: C++ code reading untrusted files, see below |
| [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) | 0.9.21 | MIT | the ZIP container of Office files, also on Linux | low |
| [qpdf](https://github.com/qpdf/qpdf) | 12.4.4 | Apache-2.0 | every change of a PDF file, AES-256 | medium: C++ code reading untrusted files, with a small wrapper. No JPEG library: pictures are copied as they are |
| [ProseMirror](https://prosemirror.net) | npm, fixed by lock file | MIT | Word editor | low |

Apple frameworks: PDFKit, PencilKit, Vision, WebKit, Quick Look, Swift Charts, UniformTypeIdentifiers.

**UnRAR:** up to milestone 1.4 the app used UnrarKit, which contains the same source. Milestone 1.5 took the fallback planned for this: the unchanged UnRAR source in our own package, with a small wrapper. The reasons: UnrarKit never returned when a part of an archive was missing, its own list function may crash on a name it cannot decode, it ran `git` during the build, and as Objective-C code it could not be tested on Linux. The same code now also runs in the Linux tests.

**Written by us:** XML tree and Office container, Word, Excel and PowerPoint models, formula engine, slide renderer, form builder. This is the largest part of the work, and I found no permissively licensed library that covers it.

**Considered and rejected:** LibreOffice as an embedded engine. It would give better fidelity and also edit the old formats, but it is very large, hard to build without a Mac, and would replace most of this architecture. It is the honest alternative if fidelity to Office matters more to you than a light native app.

## 4. Main design decisions

1. **Office files are edited in place.** The original container is kept; only changed parts are rewritten. Unknown content survives.
2. **Word: web editor.** ProseMirror in a local `WKWebView` without network. The Swift model stays the source of truth, and the editor sits behind a protocol, so a native editor can replace it once iOS 27 is the minimum. There is no exact page view while editing; a paged PDF preview shows the result.
3. **Excel: native grid**, tiles in a scroll view that draw only visible cells. Charts are shown with Swift Charts and saved as real Excel charts.
4. **PowerPoint: native canvas.** One renderer draws the editor, thumbnails, presenter mode and PDF.
5. **PDF: qpdf writes, PDFKit shows.** PDFKit's own way of saving loses parts of a file (tested in milestone 2.2), so every change is a list of steps that qpdf applies to the original.
6. **Core code without Apple frameworks** is tested on Linux within minutes, because free Macs are scarce.

## 5. Phases

Each phase ends with an app that can be installed and used.

### Phase 1 - app shell, file hub, archives

| Milestone | Content |
|---|---|
| 1.1 GATE, passed | project skeleton, both build jobs, standard Mac images (free for public repositories according to GitHub's documentation); the libraries for RAR and ZIP build for iOS and open one encrypted file each |
| 1.2, passed | CoreStorage: workspace, folders, tags, favourites, trash with recovery, bookmarks to outside files |
| 1.3, passed | hub screens for iPhone and iPad: sort, filter, multi-select, drag and drop, share, "Open in" |
| 1.4, passed | ZIP: browse without unpacking, preview or extract one file, create with levels and AES-256; names without the UTF-8 mark (7-Zip on Windows writes "Türkmençe" in the old Windows encoding and the real name in the extra field 0x7075, Korean tools use CP949) |
| 1.5, passed | RAR: browse, extract, passwords, multi-part; progress and cancel |
| 1.6, passed | search by file name and text; text of `.txt` and `.csv` now, other formats as their engines arrive |

- **Delivers:** a file manager with a full ZIP tool and a RAR extractor. Other files open in Quick Look.
- **Does not deliver:** creating RAR (the licence forbids it).
- **Accepted when:** a ZIP made here opens in 7-Zip and shows AES-256; a wrong password gives a clear message; cancelling leaves no partial files; an archive with `../` paths writes nothing outside its folder; Turkmen, Russian and Korean names survive.
- **Known limit:** when one part of a multi-part RAR is opened from Files, iOS is expected to give access to that part only. The app then asks for the folder or for all parts. Tested in milestone 1.5.
- **RAR, solved in milestone 1.5:** a missing part is reported by name instead of blocking; an open file can be read without the password although a protected one comes before it (not in a solid archive, where everything before it has to be unpacked, too); names from old tools appear in the right letters, or the user chooses the encoding.
- **Limits of the ZIP tool:** one archive has one password. When its files have different ones, the app says so and opens only those that fit.
- **Limits of the search:** it reads the text of txt, csv, tsv, md, log, json, xml, yml and yaml, the first 2 MB of each file and 100 MB in all. The text of files that another app deletes is forgotten at the next search in that folder.
- **Still to do on a real device:** "Open in" and AirDrop, also while the app is closed; iCloud Drive, also with parts of a RAR that are not downloaded yet; Stage Manager; speed.

### Phase 2 - PDF

| Milestone | Content |
|---|---|
| 2.1 | reader: scroll modes, thumbnails, contents, bookmarks, search, dark mode |
| 2.2 | annotations: highlight, underline, strikethrough, notes, shapes, stamps, Pencil ink, saved signatures |
| 2.3 | pages: merge, split, reorder, rotate, crop, extract, delete |
| 2.4 | forms: text fields, checkboxes, radio buttons, lists, dates; validate, save, flatten |
| 2.5 GATE, passed | qpdf builds for iOS; AES-256 on saving, opening protected files |
| 2.6 | text recognition for scans, permanent redaction |

- **Delivers:** a complete PDF tool.
- **Does not deliver:** certificate-based digital signatures, and calculations written in JavaScript inside forms. A signature here is a handwritten image.
- **Accepted when:** the saved file declares AES-256; redacted words cannot be found by search or text extraction; annotations and form values are visible in another PDF reader; merging keeps bookmarks and form fields, or says what was lost.
- **To verify:** which recognition languages iOS offers. Korean is reported; Russian and Turkish must be read from the system. Do not count on Turkmen.
- **If the gate fails:** no AES-256 for PDF until solved. The app will not call a weaker file AES-256.

### Phase 3 - Word and forms

| Milestone | Content |
|---|---|
| 3.1 | shared Office layer: container, XML tree, relationships, round-trip tests |
| 3.2 GATE, passed in the simulator | web editor works offline on a phone: typing, tables, Korean input, long document |
| 3.3 | Word: open, edit, save: text styles, headings, lists, alignment, spacing, links |
| 3.4 | tables, images, headers and footers, page breaks, comments, find and replace, word count |
| 3.5 | export to PDF and TXT; the converter protocol starts here; `.doc` view only, shown by Quick Look |
| 3.6 | form builder, offline answers, export to CSV and XLSX (small table writer) |
| 3.7 | Microsoft Forms in a web view with sign-in |

- **Delivers:** Word editing for ordinary documents, own surveys with export.
- **Does not deliver:** editing of tracked changes, footnotes, equations or SmartArt (kept in the file), exact Word page layout, offline Microsoft Forms.
- **Accepted when:** a document edited here opens in Word without a repair message; untouched parts are identical; the form export opens in Excel with correct Turkmen, Russian and Korean text.
- **Gate 3.2:** the web editor stays. A document with 168,000 words opened in 4.3 seconds in the simulator, and one letter in it took 0.2 seconds; ordinary documents are far below that. The speed on a real iPhone is still open. The planned trial of Apple's text tables was only half done: the class exists in iOS 18.6, but nobody has tried to build an editor with it, because the web editor passed.
- **Strict format:** files that Office saves as "Strict Open XML" can be opened, changed and saved, in Word, Excel and PowerPoint. They stay in that format.
- **Known limit:** an organisation can block sign-in from unknown apps. Then the button "Open in Safari" remains.

### Phase 4 - Excel

| Milestone | Content |
|---|---|
| 4.1 | workbook model: cells, styles, sheets, dates |
| 4.2 | formula engine: parser, dependency graph, recalculation, circular reference check |
| 4.3 | functions: SUM, AVERAGE, MIN, MAX, ROUND, IF, AND, OR, IFERROR, VLOOKUP, INDEX, MATCH, text and date functions |
| 4.4 | grid: smooth scrolling, selection, formula bar, sheet tabs, column and row size, freeze panes |
| 4.5 | formats, borders, colours, sort, filter |
| 4.6 | charts (bar, line, pie), CSV in both directions; `.xls` shown by Quick Look and imported as values |

- **Delivers:** everyday spreadsheets with live formulas.
- **Does not deliver:** macros, pivot tables, array formulas, conditional formatting (all kept in the file).
- **Accepted when:** results match values calculated by Excel in the test files; 100,000 filled cells scroll without visible stutter on an iPhone 12 Pro; unknown functions keep formula and old value; CSV keeps leading zeros and offers comma, semicolon and tab.

### Phase 5 - PowerPoint and converter

| Milestone | Content |
|---|---|
| 5.1 | presentation model: slides, layouts, masters, themes |
| 5.2 | renderer: text, shapes, images, backgrounds; placeholders for the rest |
| 5.3 | editor: filmstrip with reorder, duplicate, delete; move, resize, rotate, edit; `.ppt` view only, shown by Quick Look |
| 5.4 | presenter mode: notes, laser pointer, drawing, external screen |
| 5.5 | converters: DOCX, XLSX, PPTX, images to PDF; PDF to PNG, JPEG, TXT; CSV and XLSX; batch queue |
| 5.6 | whole-app check: accessibility, large files, memory, all formats together |

- **Delivers:** editing and presenting ordinary slides, all listed conversions.
- **Does not deliver:** animations, transitions, video, SmartArt editing (all kept in the file).
- **Accepted when:** an edited deck opens in PowerPoint without a repair message; PDF pages match the slides on screen; the external screen shows slides while the device shows notes.

## 6. Testing limits

- **Simulators:** iOS 18.6 on every push, iOS 27.2 at each milestone, one iPhone and one iPad size.
- **Only on a real device:** the feel of touch and Pencil, AirDrop, "Open in", external screen, real speed. Pencil and Stage Manager need an iPad.
- **Only with Microsoft Office:** the check for a repair message. Automatic tests cannot replace it.

## 7. Decisions needed

1. **Repository**: decided, public. Macs are free there, everyone can see the code. Commits use a neutral identity.
2. **Apple account.** Free: renew every 7 days, no iCloud folder of our own. Paid: 99 dollars a year, no weekly renewal, App Store possible. My advice: start free and decide after phase 2. Before deleting the app, move your files out of its folder.
3. **Order.** Phase 1 as written, or the phase you need most first. My advice: phase 1, because everything else stands on it.

## Sources

- Apple: [capabilities by account type](https://developer.apple.com/help/account/reference/supported-capabilities-ios), [NSTextTable](https://developer.apple.com/documentation/uikit/nstexttable), [report on PDFKit encryption](https://developer.apple.com/forums/thread/858643) (a developer's tests, not confirmed by Apple)
- [What is new in UIKit in iOS 27](https://ikyle.me/blog/2026/whats-new-in-uikit-ios-27)
- Microsoft: [no submission through Graph](https://learn.microsoft.com/en-us/answers/questions/1193927/submit-form-response-through-graph-api)
- GitHub: [Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions), [runner prices](https://docs.github.com/en/billing/reference/actions-runner-pricing), [Mac images](https://github.com/actions/runner-images)
- [ZIPFoundation: encryption request](https://github.com/weichsel/ZIPFoundation/issues/25)
