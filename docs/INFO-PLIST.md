# Info.plist, permissions and entitlements

The file is written by XcodeGen from the `info:` section of `project.yml`. Document types cannot be set through `INFOPLIST_KEY_` build settings, so a real `Info.plist` is needed.

**Rule:** a type is added in the phase that can open it. Otherwise iOS offers OmniDocs for files it cannot open.

## Document types (`CFBundleDocumentTypes`)

`LSHandlerRank` is `Alternate` everywhere: OmniDocs is offered, but does not push out Word, Excel or Files as the owner of a type.

| Extension | Type identifier | Role | Phase |
|---|---|---|---|
| .zip | `public.zip-archive` | Editor | 1 |
| .rar | `com.rarlab.rar-archive` | Viewer | 1 |
| .pdf | `com.adobe.pdf` | Editor | 2 |
| .docx | `org.openxmlformats.wordprocessingml.document` | Editor | 3 |
| .doc | `com.microsoft.word.doc` | Viewer | 3 |
| .xlsx | `org.openxmlformats.spreadsheetml.sheet` | Editor | 4 |
| .xls | `com.microsoft.excel.xls` | Viewer, can be converted into `.xlsx` | 4 |
| .csv | `public.comma-separated-values-text` | Editor | 4 |
| .pptx | `org.openxmlformats.presentationml.presentation` | Editor | 5 |
| .ppt | `com.microsoft.powerpoint.ppt` | Viewer | 5 |

Images for the converter come through the photo and file pickers. They are not declared, so OmniDocs does not appear in the share sheet of every photo.

```xml
<key>CFBundleDocumentTypes</key>
<array>
  <dict>
    <key>CFBundleTypeName</key><string>ZIP archive</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>public.zip-archive</string></array>
  </dict>
  <dict>
    <key>CFBundleTypeName</key><string>RAR archive</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.rarlab.rar-archive</string></array>
  </dict>
  <!-- phase 2 -->
  <dict>
    <key>CFBundleTypeName</key><string>PDF document</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.adobe.pdf</string></array>
  </dict>
  <!-- phase 3 -->
  <dict>
    <key>CFBundleTypeName</key><string>Word document</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>org.openxmlformats.wordprocessingml.document</string></array>
  </dict>
  <dict>
    <key>CFBundleTypeName</key><string>Word 97-2003 document</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.microsoft.word.doc</string></array>
  </dict>
  <!-- phase 4 -->
  <dict>
    <key>CFBundleTypeName</key><string>Excel workbook</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>org.openxmlformats.spreadsheetml.sheet</string></array>
  </dict>
  <dict>
    <key>CFBundleTypeName</key><string>Excel 97-2003 workbook</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.microsoft.excel.xls</string></array>
  </dict>
  <dict>
    <key>CFBundleTypeName</key><string>CSV table</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>public.comma-separated-values-text</string></array>
  </dict>
  <!-- phase 5 -->
  <dict>
    <key>CFBundleTypeName</key><string>PowerPoint presentation</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>org.openxmlformats.presentationml.presentation</string></array>
  </dict>
  <dict>
    <key>CFBundleTypeName</key><string>PowerPoint 97-2003 presentation</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>com.microsoft.powerpoint.ppt</string></array>
  </dict>
</array>
```

## Imported types (`UTImportedTypeDeclarations`)

Only RAR is imported. Apple does not list a RAR type; the identifier below is the commonly used one.

```xml
<key>UTImportedTypeDeclarations</key>
<array>
  <dict>
    <key>UTTypeIdentifier</key><string>com.rarlab.rar-archive</string>
    <key>UTTypeDescription</key><string>RAR archive</string>
    <key>UTTypeConformsTo</key>
    <array><string>public.data</string><string>public.archive</string></array>
    <key>UTTypeTagSpecification</key>
    <dict>
      <key>public.filename-extension</key><array><string>rar</string></array>
      <key>public.mime-type</key>
      <array><string>application/vnd.rar</string><string>application/x-rar-compressed</string></array>
    </dict>
  </dict>
</array>
```

**Check in phase 1:** a test asks iOS (`UTType(filenameExtension:)`) for the identifier of all ten extensions. I confirmed `public.zip-archive`, `com.adobe.pdf`, the CSV type, `.doc` and `.xls` in Apple's documents; the three `org.openxmlformats` names and `.ppt` are the usual ones but are proven by this test. If iOS answers differently, that type is corrected or imported too.

## Exported types (`UTExportedTypeDeclarations`)

- `com.omnidocs.form` (`.omniform`): a form with its questions and answers. One file for each form, so that it can be moved, copied and shared like every other file.
- `com.omnidocs.file-path` tells our own windows which file is being dragged, so that a file dropped inside the app is moved and not copied. No file has this type.
- `com.omnidocs.pdf-pages` does the same for pages of a PDF file, and `com.omnidocs.slide` for the slides of a presentation.

## Other keys

| Key | Value | Why | Phase |
|---|---|---|---|
| `LSSupportsOpeningDocumentsInPlace` | true | edit the file where it is, no hidden copies | 1 |
| `UIFileSharingEnabled` | true | the workspace is visible in the Files app, so files can be saved before the app is deleted | 1 |
| `UILaunchScreen` | empty dictionary | full screen size | 1 |
| `UIApplicationSceneManifest` / `UIApplicationSupportsMultipleScenes` | true | several windows, Stage Manager | 1 |
| scene role `UIWindowSceneSessionRoleExternalDisplayNonInteractive` | presenter scene | slides on the external screen, notes on the iPad. Exact name to verify in phase 5 | 5 |
| `UISupportedInterfaceOrientations` | portrait, both landscapes | iPhone | 1 |
| `UISupportedInterfaceOrientations~ipad` | all four | needed for multitasking | 1 |
| `ITSAppUsesNonExemptEncryption` | open | only asked by the App Store; must be answered properly, because UnRAR and qpdf bring their own encryption code | store only |

Left out on purpose: `UIRequiresFullScreen` (blocks multitasking), `UISupportsDocumentBrowser` (we use our own hub), `UIBackgroundModes` (nothing needs it).

## Permissions

| Key | Text shown to the user | Needed for | Phase |
|---|---|---|---|
| `NSCameraUsageDescription` | "OmniDocs uses the camera when you add a photo to a form." | file upload in forms, also inside Microsoft Forms | 3 |
| `NSMicrophoneUsageDescription` | "OmniDocs uses the microphone when you record a video for a form." | video option of the same upload menu | 3 |
| `NSPhotoLibraryAddUsageDescription` | "OmniDocs saves exported pages to your photos." | saving PNG or JPEG pages to Photos | 5 |

Nothing is asked for files (system picker), choosing photos (system photo picker), Apple Pencil, AirDrop, text recognition or AirPlay.

`PrivacyInfo.xcprivacy` declares no tracking and no collected data, plus the reasons for file dates, free disk space and user defaults. Required by the App Store only, but cheap to keep right from the start.

## Entitlements

| Entitlement | Free Apple ID | Decision |
|---|---|---|
| iCloud documents, CloudKit | no | not used. Files in iCloud Drive still open and save through the system picker |
| App groups | yes | only if a share extension is added later |
| Increased or extended memory | no | not used; large files are read in pieces |

There is no share extension in the plan. "Open in OmniDocs" and AirDrop work through the document types above, and each extension uses up one more of the few app IDs a free Apple ID gets per week.
