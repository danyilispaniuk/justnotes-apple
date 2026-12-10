# JustNotes for iOS / iPadOS / macOS

A native SwiftUI notes app for iPhone, iPad and Mac, modelled on the Android app in `../justnotes-android`. Unlike the Android version, it has **no API or network layer**: all notes are stored locally on the device.

## Keeping this file current

**Update this file after every major implementation** (a finished phase, a new screen, a model or storage change, a new dependency). In the same change:
1. Tick the finished items in **Roadmap** and add any new follow-ups.
2. Update **Architecture** and **File layout** to match the code.
3. Add a dated entry to **Changelog** (newest first): what changed and anything not done or not verified.
4. Record any new conventions or decisions under **Decisions**.

Keep it short and true to the code. Remove anything that is no longer accurate.

## Scope

- Each note has a **title** and **text**, plus `createdAt` / `updatedAt` dates.
- Local storage only, with no accounts or own backend. iCloud sync between the user's own devices is planned for phase 4.
- The Android app's "Notepads" (note groups) are **out of scope** for now.
- Android → iOS naming: `header` → `title`, `notes` → `text`.

## Tech stack

- Swift, SwiftUI, SwiftData
- Deployment target: iOS / iPadOS 17.6, macOS 14.0 (SwiftData needs iOS 17 / macOS 14)
- Devices: iPhone, iPad and Mac (native SwiftUI macOS app, not Mac Catalyst), from one app target
- No third-party dependencies
- Xcode 27. The project uses Xcode 27's `project.xcproj` format, so older Xcode versions can't open it.
- Needs macOS with Xcode to build and run. The main dev machine is Windows, so Swift files can be written there but must be built on a Mac.
- Tests use Swift Testing (`import Testing`).

## Build and run (on a Mac)

Open `JustNotes.xcodeproj` in Xcode. It was created in Xcode's UI and is committed to git; only `xcuserdata/` is ignored.

The `JustNotes` folder is linked as a whole, so new files added under it are picked up automatically. Build and run with `Cmd+R` on an iPhone or iPad simulator.

Tests: `Cmd+U` in Xcode, or `xcodebuild test -scheme JustNotes -destination 'platform=iOS Simulator,name=<simulator>'`. **There is no test target yet**, so tests can't run until one is added (see Roadmap).

## Architecture

- **Model:** `Note` is a SwiftData `@Model` with `id: UUID`, `title`, `text`, `createdAt: Date`, `updatedAt: Date`. It's ready for iCloud sync: every property has a default value and nothing is unique, since CloudKit supports neither (plain properties; renamed from `created` / `updated` with no migration, see Decisions). `Note.matches(_:)` holds the search rule (case-insensitive on title or text, blank query matches all) so it can be unit-tested. **Text and attachments (phases 9–10):** a note's body is a `NoteContent` (`Models/NoteContent.swift`): text parts with `NoteAttachment`s between them in any order (`.drawing(Data)` PencilKit data, `.photo(Data)` JPEG, `.code(String)`), always one more text than attachments (`texts[0]`, `attachments[0]`, `texts[1]`, …), so there's a place to type above, between and below them. `insert(_:at:)` splits a text part at a `Position` (text index + UTF-16 offset, the cursor) and drops a line break right at the split; `append`, `removeAttachment` (joins the texts around it), `replaceAttachment` and `moveAttachment(at:by:)` (swaps with the neighbouring attachment; texts stay) keep the texts right. A note with attachments stores it in `contentData: Data?` (a binary property list, `@Attribute(.externalStorage)`, optional so it's a lightweight migration and CloudKit-friendly); a note without keeps `contentData` nil and its text in `text` only. `text` always holds all the text (`plainText`: the non-blank text parts and code snippets joined by a blank line), so search, cards and summaries don't decode the content. Phase 9's encoding (`texts` + `drawings`) and phase 8's `drawingData` are still read; both move to the current form the next time the note is saved. `Note.firstPicture` (the first drawing or photo) is what the card shows.
- **Storage:** `NotesContainer.make(syncEnabled:inMemory:)` (`Data/NotesContainer.swift`) is the one place the store is set up, for the app, `previewContainer` and the tests. With sync off it sets `cloudKitDatabase: .none`, so the store stays local even if an iCloud entitlement is added; with sync on it uses `.private(CloudSync.containerIdentifier)`. `JustNotesApp` passes the container with `.modelContainer(_:)`. Views read with `@Query` and write via `@Environment(\.modelContext)`.
- **Sample data:** none in the app: a fresh install starts with no notes and shows "No notes yet". `SampleNotes.make()` (8 notes of different lengths and ages) is only used by `previewContainer`, the in-memory container for SwiftUI previews. Older installs may still have a `didSeedSampleNotes` flag in `UserDefaults`; nothing reads it.
- **Main page (`NotesListView`):** titled "Recent notes", `@Query` sorted by `updatedAt` descending, `.searchable` using `Note.matches`, a **+** toolbar button that pushes an empty `NoteEditorView` (`navigationDestination(isPresented:)`), and a Google Keep-style staggered grid (`MasonryLayout`, columns at least 165 pt wide, 12 pt spacing): 2 columns on iPhone in portrait, 4 in landscape and on the open iPhone Duo, more on iPad. Each card goes into the shortest column, so cards of different heights pack without gaps. `ContentUnavailableView` for no notes and for no search results. Long-press (iPhone, iPad) or right-click (Mac) on a card shows a **Delete** context menu.
- **Two layouts:** in compact width (iPhone, iPad in narrow multitasking) a `NavigationStack`: tapping a card pushes `NoteEditorView` via `navigationDestination(for: Note.self)`, and **+** pushes an empty one. In regular width (iPad) and always on macOS a `NavigationSplitView`: the grid is the sidebar column (320–640 pt wide), the editor is the detail column, and the selected card gets an accent border. The detail column shows the `EditorTarget` in `selection` (`.note(Note)` or `.new(UUID)`), with `.id(selection)` so switching notes makes a fresh editor (the old one saves as it disappears). With nothing selected it shows "No note selected". Changing the iPad window between widths switches layouts and drops the current selection.
- **Card (`NoteCard`):** the card's height follows its content, like Google Keep: the bold title is always shown in full, the text takes 1 to 7 lines, then the formatted `updatedAt` date, on a rounded `Color.cardBackground`. An empty title or empty text is hidden.
- **Editor (`NoteEditorView`):** one screen for new and existing notes, like Google Keep: a multi-line title field (on the Mac a `TextEditor` in a rounded box with an accent outline while focused, sized by a hidden copy of the title, because a Mac `TextField` is a bordered one-line control where Return ends editing), the note field: one `ScrollView` with the note's text parts and attachments in order, and an "Edited …" footer for existing notes. Text parts and code snippets are `NoteTextView`s (`Editing/NoteTextView.swift`, a `UITextView` / `NSTextView` that grows with its text and reports the cursor; SwiftUI's text fields can't report the cursor before iOS 18 / macOS 15), the first with a "Note" placeholder and the last one with "Text". The editor remembers the last cursor (`insertionPoint`); **Insert** (toolbar menu: Drawing on iPhone and iPad, Photo, Code Snippet) puts the new attachment there, splitting the text, or at the end when no text was edited. A tap on the empty space below focuses the last text (`focusRequest`). Each attachment has Move Up / Move Down / Delete (context menu on pictures, the **⋯** button on code snippets); Delete is confirmed and joins the texts around it. There's no Save button. Changes are saved when leaving the screen (`onDisappear`), when the app leaves the foreground (`scenePhase`) and after inserting, moving or deleting an attachment. A new note opens with the title focused, and **Done** (shown while the title or any text view is being edited) hides the keyboard. A saved note has a **Delete** (trash) toolbar button, also `Cmd+Delete`. After deleting, the editor dismisses itself on iPhone or calls `onDelete` (which clears the selection) in the split view.
- **Code snippets (phase 10):** a rounded box with a "Code" bar (Copy, **⋯**) over a monospaced `NoteTextView(style: .code)` without autocorrection, smart quotes or dashes. `CodeEditing` (`Editing/CodeEditing.swift`, pure and tested) turns a keystroke into a `CodeEdit` like an IDE: `{ [ ( < " '` add their closer with the cursor between (not right before a word, quotes not after a letter as in `don't`, `<` not after a space as in `a < b`); with a selection the pair wraps it; typing a closer right before the same one steps over it; Backspace between an empty pair deletes both; Return keeps the line's indentation and between `{}` `[]` `()` opens an indented line; Tab inserts four spaces. The text views apply the edit through `UITextInput.replace` / `NSTextView.insertText`, so it can be undone. The auto-closing is only in code snippets, not in the note text.
- **Text formatting (phase 11):** the note text is Markdown, styled live while typing (no separate rich-text storage): headings `# ` to `###### ` (h1–h6: title1, title2, title3, headline, subheadline, footnote sizes, all bold), bulleted lists `- ` (also `* `, `• `), numbered lists `1. ` / `1) `, strikethrough `~~text~~`, underline `<u>text</u>` (Markdown has no underline; the HTML tag works in Obsidian, GitHub and VS Code) and highlights in six colors (`HighlightColor`: yellow as `==text==`, the others as `<mark style="background: palegreen">text</mark>` with a light CSS color name: palegreen, lightskyblue, pink, plum, peachpuff; a `<mark>` with another or no color shows as yellow). Highlights are drawn as a see-through (35 %) background of the system color, so text stays readable in dark mode. `MarkdownStyling` (`Editing/MarkdownStyling.swift`, pure, tested) finds the styled ranges; `NoteTextView` (prose style) restyles its text storage after every change (not while an input method is composing), with the marks dimmed (`tertiaryLabel`) and list marks in `secondaryLabel`. The editor's **Format** toolbar menu (enabled once a text part has been edited) has Heading (Normal Text, Heading 1–6; `Cmd+Option+0…6`), Bulleted List (`Cmd+Shift+8`), Numbered List (`Cmd+Shift+7`), Underline (`Cmd+U`), Strikethrough (`Cmd+Shift+X`) and Highlight (Yellow, Green, Blue, Pink, Purple, Orange, Remove Highlight; Yellow is `Cmd+Shift+H`). A highlight command on text that's already highlighted changes its color, or removes it when it's the same color. `MarkdownEditing` (`Editing/MarkdownEditing.swift`, pure, tested) turns a command into a `CodeEdit` on the selected lines or text: the same heading or list again switches it off, a heading replaces a list mark and vice versa, numbered lists are counted from 1, underline / strikethrough wrap the selection (or insert an empty pair at the cursor) and unwrap it when it's already wrapped. The editor sends the edit to the text part last edited (`textSelection`, `formatRequest` → `NoteTextView.editRequest`), which makes it through `UITextInput.replace` / `NSTextView.insertText` so it can be undone. Return at the end of a list item starts the next one (`- `, or the next number, same indentation); Return on an empty item ends the list. Cards show the text without the marks (`MarkdownStyling.cardText`: headings bold, bullets as "•", strikethrough and underline as styles), and export file names drop them (`plainLine`). The export writes the Markdown as it is.
- **Photos (phase 10):** **Insert → Photo** opens the system photo picker (`.photosPicker`, up to 10, no photo-library permission needed). Each photo is loaded, turned upright and scaled down to at most 2048 px on the longest side, then stored as JPEG (quality 0.8) by `PhotoStorage.prepared` (`Photos/PhotoStorage.swift`, ImageIO, off the main thread), and inserted in the picked order at the cursor. `PhotoView` shows a photo at page width in the editor and up to 120 pt on cards, decoded for the size it's shown at.
- **Delete:** always confirmed with the shared `deleteNoteConfirmation` dialog ("Delete this note?" / "This can't be undone.", `Views/DeleteNoteConfirmation.swift`), then `NoteEditing.delete`. From the grid, the note's editor is closed first and the delete runs on the next main-actor turn, so the editor never shows a deleted note.
- **Save rules (`NoteEditing.save`, `Models/NoteEditing.swift`):** kept out of the view so they can be tested. An empty new note is discarded. A new note with content is inserted. An unchanged note isn't touched, so its `updatedAt` date stays. A changed note gets the new values and `updatedAt = now`, which moves it to the top. An existing note cleared completely (title and text blank) is deleted, like Keep. "Blank" means only whitespace. `save` ignores a note that's already deleted, so an editor closing on a deleted note can't bring it back. Every write ends with `modelContext.save()` (see Decisions).
- **Auto export to Markdown (`Export/`):** the toolbar's **Export** button (`.secondaryAction`, in the overflow menu on iPhone) opens `ExportSettingsView`, where the user picks a folder once with `fileImporter` (any Files location: iCloud Drive, On My iPhone, a Mac folder). `AutoExport` (`@Observable`, passed with `.environment`) keeps the folder as a bookmark in `UserDefaults` (`exportFolderBookmark`; security-scoped on macOS) and exports after every `ModelContext.didSave` and once at launch. The export copies the notes into `ExportedNote` values on the main actor, then `MarkdownExport.writeToPickedFolder` writes them on a background task, one export after another, with file coordination. Files go into a `JustNotes` subfolder of the picked folder: one `.md` per note with front matter (`id`, `created`, `updated`), the title as `# heading`, then the text. The file name is the title (or the text's first line, or "Untitled"), with unsafe characters removed and at most 60 characters; same names get " 2", " 3" in creation order, ignoring case. A hidden `.justnotes-export.json` lists the files the app wrote, so files of deleted or renamed notes are removed and other files are never touched. Unchanged files aren't rewritten. Turning export off keeps the files. Attachments are exported where they are in the note: **drawings** as PNGs named after the note (`Trip.png`, then `Trip (2).png`…), **photos** as JPEGs (`Trip (photo).jpg`, then `Trip (photo 2).jpg`…), both linked as `![Drawing](Trip%20%282%29.png)` / `![Photo](…)` (percent-encoded, `MarkdownExport.linkPath`), and **code snippets** as fenced code blocks inside the Markdown (`codeBlock`: the fence is longer than any backtick run in the code). The front matter adds `drawings: N` (more than one drawing) and `photos: N`. A note's name is only used when none of its files (`.md` and every picture) clash with an earlier note's, so pictures never overwrite each other. `ExportedNote` carries the whole `NoteContent`. Photos are written as they are, only when their SHA-256 in the manifest changed or the file is missing. `DrawingPNG.render` draws the strokes on white in light mode at 2× (at most 16384 px on the longest side), in GPU-sized strips stitched on the CPU, off the main thread. The manifest is now `{files, drawings}`, where `drawings` maps each picture (PNG or JPEG) to a SHA-256 of the data it came from, so a PNG is only rendered again when the drawing changed or the file is missing; the old plain-list manifest is still read. The renderer is passed into `MarkdownExport.write`, so the tests use a fake one.
- **Drawings with Apple Pencil (`Drawing/`, phase 8):** any number of PencilKit drawings per note, among the text, photos and code (see Model). On iPhone, iPad (and visionOS) **Insert → Drawing** opens an empty `DrawingEditorView` and, on **Done**, inserts the drawing at the cursor remembered when it opened; a tap on a drawing (or **Edit Drawing** in its context menu) opens that one. The editor tracks which drawing is open (`DrawingTarget`: `.existing(index)` or `.new`) and puts the result back in `finishDrawing`. `DrawingEditorView` is (full screen on iOS, a sheet on visionOS): a `PKCanvasView` (`DrawingCanvas`, `UIViewRepresentable`) with the system `PKToolPicker` (pens, eraser, lasso, ruler, colors, undo), **Clear** (confirmed) and **Done**. `drawingPolicy = .default`: on iPad the Pencil draws and a finger scrolls (the tool picker can turn on finger drawing); on iPhone a finger draws. The page (`GrowingCanvasView`, a `PKCanvasView` subclass) is `DrawingStorage.pageWidth` (768 pt) wide on every device, zoomed to fit the screen width (pinch to zoom in up to 4×), so a drawing looks the same on iPad and iPhone; it scrolls only downward and is always at least two screens tall, with one screen of empty space below the lowest stroke, so it grows as you draw. **Done** hands back the drawing only if it changed, so opening and closing isn't an edit; an empty drawing comes back as nil (`DrawingStorage.data(for:)`), which removes a cleared drawing and doesn't add an empty new one. Closing the drawing saves the note (`onDismiss: finishDrawing`). `DrawingPreview` renders the strokes (`PKDrawing.image`, in the current light or dark appearance) for the width it's shown at (`DrawingStorage.renderScale`, measured with `onGeometryChange`), cut top to bottom into strips of at most 4096 px (`DrawingStorage.stripRects`, stacked in a `VStack`), because a GPU texture can't be taller than 8192 px on the Simulator (16384 on many devices). In the editor it shows the whole page width below the text (`fillsPageWidth`, `DrawingStorage.renderRect`), so a drawing keeps its size and place relative to the page. Drawings are part of the note field: the text parts and drawings scroll together in one `ScrollView` between the title and the "Edited" footer (see Editor). Tapping the drawing opens it (`onTapGesture`, not a `Button`, which took scroll drags as taps). On cards the first drawing is cropped to the strokes, fills the card's width and is cut off at 120 pt, showing its top part instead of shrinking a tall drawing into a strip. The Mac shows drawings but can't edit them (macOS PencilKit has no canvas). `NoteEditing.save(title:content:)` saves a `NoteContent` (the older `save(title:text:drawing:)` wraps it); a drawing alone keeps a note, clearing the only drawing of an otherwise empty note deletes it, and the content is compared as a whole to decide if the note changed. The Markdown export writes each drawing as a PNG next to its note (see Auto export) and keeps `drawing: true` in the front matter; a drawing-only note's files are `Drawing.md` and `Drawing.png`.
- **Summaries with Apple Intelligence (`Summary/`):** the editor's **Summarize** button (sparkles, `Cmd+Shift+S`) opens `SummarySheet`, which summarizes the current title and text right away and offers **Copy**, **Insert at Top** (adds the summary and a blank line above the text; saved like any edit) and **Try Again**. Closing the sheet cancels the request. `NoteSummarizer` uses the Foundation Models framework (on-device model, iOS / macOS / visionOS 26+), behind `#if canImport(FoundationModels)` and `#available`, because the app still supports iOS 17.6 and macOS 14. `NoteSummarizer.availability` (checked when the editor appears) hides the button on older systems and devices without Apple Intelligence; when Apple Intelligence is off or still downloading, the button stays and the sheet says so. The steps are in `SummaryPipeline`, apart from the model so they're testable with a fake: a note up to 6,000 characters is one request; a longer one is split by `TextChunker` (between lines, then words), each part is summarized, then the part summaries are combined (a few rounds at most). If the model reports `exceededContextWindowSize`, the part size is halved and it starts again, down to 750 characters. Each request uses a new `LanguageModelSession`, temperature 0.3 and at most 200 answer tokens, and asks for the note's own language. Nothing is stored: the summary exists only in the sheet unless inserted.
- **Platform differences:** kept to `#if os(macOS)` / `#if os(iOS)` blocks. `Color.cardBackground` (`Views/Color+Platform.swift`) is `secondarySystemBackground` on iOS and `controlBackgroundColor` on macOS. The inline navigation title is iOS-only. On macOS the window opens at 900 × 650. **+** has the shortcut `Cmd+N` (also works with an iPad keyboard). `moreToolbarItems` (**Export** and **Appearance**) uses `.secondaryAction` on iOS (the **⋯** menu) and `.primaryAction` on macOS, so on the Mac they sit right next to **+**. On the Mac the search field is in the sidebar above the grid (`.searchable(placement: .sidebar)`), so it's always shown in full; the editor's **Done** calls `makeFirstResponder(nil)` before clearing the focus, because clearing it alone moved the focus into the search field; and changing the appearance cross-fades each window for 0.3 s (`Appearance.apply(animated:)`, a `CATransition` on the window's frame view). Don't use UIKit/AppKit types outside these blocks.
- **Appearance:** the app uses only system colors, so it follows the device's light or dark mode. The toolbar has an **Appearance** button (a `Menu` with a drop-down showing the current mode's icon, holding an inline System / Light / Dark picker; in the **⋯** menu on iPhone and iPad, next to **+** on the Mac) (System / Light / Dark); the choice is an `Appearance` value in `@AppStorage(Appearance.storageKey)` and `JustNotesApp` applies it: `.preferredColorScheme(appearance.colorScheme)` on iOS, `NSApp.appearance = appearance.nsAppearance` on macOS (see Decisions).

## File layout

```
JustNotes.xcodeproj/         Xcode project (app target only for now)
JustNotes/
  Assets.xcassets            asset catalog (accent color, AppIcon)
  JustNotesApp.swift         app entry, model container, appearance
  Models/Note.swift          SwiftData model + search matching
  Models/NoteEditing.swift   save rules for the editor (create, update, discard, delete)
  Models/NoteContent.swift   a note's text parts and attachments (drawings, photos, code) in order (no SwiftData, testable)
  Editing/NoteTextView.swift growing UITextView / NSTextView that reports the cursor; prose and code styles
  Editing/CodeEditing.swift  IDE-style typing help for code: auto-closing pairs, indentation (pure, testable); `CodeEdit`
  Editing/MarkdownStyling.swift  Markdown headings, lists, ~~strike~~, <u>underline</u>: styled ranges, card text, plain lines (pure, testable)
  Editing/MarkdownEditing.swift  Format commands and Return in lists as edits (pure, testable)
  Photos/PhotoStorage.swift  scaling picked photos down to JPEG, decoding for display, PhotoView
  Models/Appearance.swift    System / Light / Dark choice (stored in UserDefaults)
  Data/SampleNotes.swift     sample notes and the preview container (previews only)
  Data/NotesContainer.swift  store setup and the iCloud sync switch (`CloudSync.isEnabled`, off)
  Views/NotesListView.swift  main page (grid, search, + button, empty states, stack / split layouts)
  Views/NoteCard.swift       grid card
  Views/MasonryLayout.swift  staggered (masonry) grid layout
  Views/Color+Platform.swift colors that differ between iOS and macOS
  Views/NoteEditorView.swift new / edit note screen, with Delete
  Views/DeleteNoteConfirmation.swift  shared "Delete this note?" dialog
  Views/ExportSettingsView.swift      pick / change / turn off the export folder, last export status
  Views/SummarySheet.swift   summary of the open note: progress, Copy, Insert at Top, Try Again
  Summary/SummaryPipeline.swift  TextChunker, the summarize-in-parts steps, SummaryError, SummaryAvailability (no model, testable)
  Summary/NoteSummarizer.swift   Apple Intelligence (Foundation Models) adapter and availability
  Drawing/DrawingCanvas.swift    PKCanvasView + PKToolPicker for SwiftUI, and the growing, zoom-to-fit page (iOS, visionOS)
  Drawing/DrawingEditorView.swift  full-screen drawing with Clear and Done (iOS, visionOS)
  Drawing/DrawingPreview.swift   DrawingStorage (Data <-> PKDrawing, rendering) and the preview on cards and in the editor
  Export/MarkdownExport.swift  note → Markdown, file names, writing the folder (no SwiftUI, testable)
  Export/DrawingPNG.swift     drawing → PNG for the export (white background, stitched strips)
  Export/AutoExport.swift      remembered folder (bookmark) and running exports in the background
JustNotesTests/              not yet part of any Xcode target
  MarkdownExportTests.swift  Markdown contents, file names, writing and cleaning the folder, pictures and code blocks
  SummaryPipelineTests.swift splitting text; summarizing in parts, combining, retrying smaller (fake model)
  DrawingStorageTests.swift  empty drawing stored as nil, round trip, rendering
  NoteSearchTests.swift      search matching
  NoteEditingTests.swift     editor save and delete rules, several drawings, phase 8 notes
  NoteContentTests.swift     inserting at the cursor, moving, removing, joining texts, encoding (also phase 9's)
  CodeEditingTests.swift     auto-closing pairs, stepping over, wrapping, Backspace, Return indentation, Tab
  MarkdownEditingTests.swift headings, lists, underline / strikethrough commands, Return in lists; styled ranges, card text (MarkdownStylingTests); highlights (HighlightTests)
  PhotoStorageTests.swift    photos scaled down, not up; non-images rejected
  NotesContainerTests.swift  local store works; duplicate ids allowed
  AppearanceTests.swift      appearance choices map to color schemes; stored values stay the same
Tools/AppIcon/               Python + Pillow scripts that generate AppIcon.appiconset (not part of the app)
```

To regenerate the icon (needs Python with Pillow): `python -I Tools/AppIcon/make_appiconset.py ../justnotes-android/app/src/main/res/drawable/ic_launcher_foreground.xml JustNotes/Assets.xcassets/AppIcon.appiconset`. `render_launcher.py` draws the Android vector paths; the logo fills 66 % of the icon width.

## Roadmap

### Phase 1: main page with sample notes (builds; tests pass; checked on the iPhone simulator)
- [x] Xcode project created in Xcode's UI and committed
- [x] `Note` model
- [x] Sample notes, seeded once on first launch, plus preview container
- [x] `NotesListView`: title, newest-first sort, search, staggered grid, empty states (`ContentUnavailableView`)
- [x] `NoteCard`: full title, text 1 to 7 lines
- [x] Tap opens a read-only detail view (replaced by the editor in phase 2)
- [x] **+** button (placeholder until phase 2)
- [x] Tests: search filter; seeding runs only on an empty store
- [x] Build on a Mac (0 errors)
- [ ] Add a JustNotesTests unit test target (Swift Testing, host app JustNotes) that includes the `JustNotesTests` folder
- [x] Run the tests (8 pass, run as a temporary Swift package on macOS because there's no test target yet)
- Apple Vision stays in Supported Destinations: visionOS support is planned for later (see Later / ideas)
- [x] Set the macOS minimum deployment to 14.0
- [x] Build for macOS (0 errors; built app's minimum is macOS 14.0)
- [x] Run on macOS (My Mac): create, edit and delete work (user tested, 2026-12-08)
- [x] Set a real bundle identifier: `com.danyilispaniukpersonalteam.JustNotes` (team `8U8CWL6976`, set in Xcode). The iCloud container in Phase 4 must use the same ID
- [x] Check on the iPhone simulator (iPhone 18 Pro, iOS 27.2), portrait and landscape; relaunch keeps notes and doesn't re-seed
- [x] Check on an iPhone Duo simulator (iOS 27.2 build 24B91016s): closed, half-open and open
- [x] Check on iPad: works on a real iPad Air 11-inch (M3) with iPadOS 27 (user tested, 2026-12-08)
- [x] Fix dates on iOS 26 (every card showed 1. 1. 2001): renamed `updated` to `updatedAt`
- [ ] Check on iOS 17 and 18 (no simulators installed; iPhone 8 can't run iOS 17, use iPhone SE 2nd generation; the iOS 17 simulator is about a 7 GB download)

### Phase 2: create and edit (done; on `main`)
- [x] New note screen (title + text): **+** opens an empty `NoteEditorView`
- [x] Edit note screen: tapping a card opens `NoteEditorView`; saves on back and when the app goes to the background; editing bumps `updatedAt` so the note moves to the top
- [x] Empty new notes are discarded; clearing an existing note deletes it (like Google Keep)
- [x] Tests for the save rules (`NoteEditingTests`)
- [x] Check create / edit / delete on iPhone, iPad and Mac (user tested, 2026-12-08)

### Phase 3: delete and iPad layout (done; on `main`)
- [x] Delete with confirmation: card context menu (long-press / right-click) and a trash button in the editor (`Cmd+Delete`)
- [x] Split view on iPad (regular width) and Mac: grid on the left, editor on the right, selected card highlighted
- [x] Tests: delete removes the note; saving a deleted note does nothing
- [x] Check delete and the split view on iPhone, iPad and Mac (user tested, 2026-12-08)
- [ ] Check which layout the open iPhone Duo gets (regular width would mean the split view)
- No swipe-to-delete: swipe actions only work in a `List`, and the grid is a custom layout. The context menu replaces it.

### Phase 4: iCloud sync (prepared, switched off; on `main`)
Sync needs a paid Apple Developer account or a school (Developer University Program) team: free accounts can't use iCloud. So the code is ready but off, and the app stays local until then.
- [x] Make `Note` CloudKit-compatible: no `@Attribute(.unique)` on `id`, a default value for every property
- [x] One store setup (`NotesContainer`) with a switch, `CloudSync.isEnabled` (now `false`), and an explicit local store while it's off
- [x] Sample notes: not added when sync is on (since 2026-12-07 they're never added)
- [x] Tests: the local store works; duplicate ids are allowed (`NotesContainerTests`)
- [x] Build on a Mac and run the tests. Removing the unique constraint and adding defaults changes the model: if an older build's store fails to open, delete and reinstall the app (see Decisions)
- [ ] An older store does open, but the migration resets every note's `createdAt` / `updatedAt` to the launch time (seen on the iPhone 18 Pro simulator with the Nov 30 store; text and ids were kept). Fine before release (reinstall), but find the cause before the model changes again after shipping

**To turn sync on** (once a paid or school team is available, on a Mac):
1. In Xcode, select that team under Signing & Capabilities and set a real bundle identifier, such as `com.danyilispaniuk.justnotes`.
2. Add the **iCloud** capability, tick **CloudKit**, and add the container `iCloud.com.danyilispaniuk.justnotes` (it must match `CloudSync.containerIdentifier`).
3. Add **Background Modes** and tick **Remote notifications**, so changes from other devices arrive while the app runs.
4. Set `CloudSync.isEnabled = true` in `Data/NotesContainer.swift`.
5. Test on two devices signed in to the same iCloud account: create, edit and delete on one, check the other; also offline and signed out of iCloud.
6. Before any public release, deploy the CloudKit schema from Development to Production in the CloudKit Console.
- [ ] Turn sync on (steps above)
- [ ] Check sync between iPhone, iPad and Mac
- [ ] Consider merging duplicate notes (same `id`) that sync could create

### Phase 5: app icon (done; on `main`)
- [x] Make the icon from the Android app's newest artwork, the adaptive launcher icon (`../justnotes-android/app/src/main/res/drawable/ic_launcher_foreground.xml` on the `#F0EFEB` background), not the older `front.svg` / `justnotes-big.svg`
- [x] Add `JustNotes/Assets.xcassets/AppIcon.appiconset`: iOS/iPadOS 1024 × 1024 light, dark and tinted, and the macOS sizes 16 to 512 @1x/@2x
- [x] Set **App Icon** to `AppIcon` (`ASSETCATALOG_COMPILER_APPICON_NAME`, added to `project.xcproj` by hand because the Xcode setting didn't save); the build now has `Assets.car` and `CFBundleIconName = AppIcon`
- [x] The icon shows on the devices (user checked, 2026-12-08)
- [ ] Maybe later: retouch the artwork (edit `Tools/AppIcon` and regenerate)

### Phase 6: auto export to Markdown (done; on `main`)
- [x] Pick an export folder once (`fileImporter`), remembered as a bookmark
- [x] Export every note as a `.md` file into `<folder>/JustNotes` after every save and at launch; remove files of deleted notes
- [x] Settings sheet from the toolbar: folder, last export, Export Now, turn off
- [x] Tests: Markdown contents, file names, writing and cleaning the folder (`MarkdownExportTests`)
- [ ] On the Mac, in Xcode: target **Signing & Capabilities → App Sandbox → File Access → User Selected File**, change **Read Only** to **Read/Write** (now `ENABLE_USER_SELECTED_FILES = readonly`), or the Mac app can't write the files
- [x] Export to an iCloud Drive folder works (user tested, 2026-12-08); On My iPhone checked on the simulator (2026-12-07)
- [ ] Not checked: moving or deleting the export folder while export is on
- [ ] Cosmetic: the Export sheet shows an On My iPhone folder as "File Provider Storage/JustNotes"
- [ ] Maybe later: import notes back from the `.md` files (the front matter `id` makes it possible)

### Appearance (done; on `main`)
- [x] System / Light / Dark choice in the **⋯** menu, remembered between launches; the app already followed the device's dark mode through system colors
- [x] Fix on Mac: switching back to System kept the window dark (now `NSApp.appearance`)
- [x] Check on the Mac (user tested: switching modes, the fade, the toolbar)
- [x] Light and dark mode work correctly (user tested, 2026-12-08)

### Phase 7: summarize with Apple Intelligence (code written on branch `phase-7-summarize`, not yet built)
- [x] **Summarize** button in the editor, shown only where Apple Intelligence can run (iOS / iPadOS / macOS 26+ on supported devices)
- [x] Summary sheet: Copy, Insert at Top, Try Again; messages for Apple Intelligence off, not ready, unsupported language, too long
- [x] Long notes summarized in parts and combined; smaller parts if the context window is exceeded
- [x] Tests with a fake model (`SummaryPipelineTests`)
- [ ] Build on a Mac (Xcode with the iOS / macOS 26 SDK) and run the tests
- [ ] Check on the iPad Air (M3): short note, long note (several parts), Insert at Top, Copy, closing the sheet early, Apple Intelligence turned off
- [ ] Check the note languages you use (Ukrainian, Czech?): `unsupportedLanguageOrLocale` shows a message
- [ ] Check on the Mac (needs macOS 26 with Apple Intelligence on) and that the button is hidden on iOS 17/18
- [ ] Maybe later: save the summary on the note and show it on the card (model change + Markdown export)

### Phase 8: drawing with Apple Pencil (code written on branch `phase-8-drawing`, from `phase-7-summarize`; builds, tests pass, checked on the iPad simulator)
- [x] `Note.drawingData` (PencilKit drawing, external storage)
- [x] Draw button and full-screen PencilKit canvas with the tool picker on iPhone and iPad; Clear and Done
- [x] The page grows downward as you draw (always one empty screen below the lowest stroke); fixed 768 pt width zoomed to fit, pinch to zoom
- [x] Drawing preview in the editor and on cards (also on the Mac, view only)
- [x] Save rules: a drawing alone keeps a note; drawing changes bump `updatedAt`
- [x] Export marks notes with a drawing (`drawing: true`)
- [x] Tests: drawing save rules (`NoteEditingTests`), `DrawingStorageTests`, export marks (`MarkdownExportTests`)
- [x] Build on a Mac and run the tests (63 pass in the temporary SwiftPM runner; `drawingSurvivesTheRoundTrip` needs the real test target)
- [x] Check on the iPad Air 13-inch simulator (iPadOS 26.0, finger): draw, Done, preview in the editor and on the card, tap the drawing to edit again
- [x] Show the drawing bigger in the editor: page width instead of a 180 pt crop
- [x] Long drawings: the canvas page grows while drawing; the card shows its top part
- [x] Note field scrolls as one page: text and drawing together (iPad simulator: typing, Return, scrolling, tap to open; Mac: off-screen render)
- [ ] Check on the iPad with Apple Pencil: draw, erase, lasso, undo, Clear, Done; tool picker shows and hides; finger scrolls; the page grows when drawing near the bottom; zoom and rotation; drawing in dark mode; preview on the card
- [ ] Check on iPhone (finger drawing) and that the Mac shows drawings
- [x] Export drawings as PNG next to the `.md` file, linked from it, re-rendered only when the drawing changes
- [ ] Maybe later: drawing on the Mac

### Phase 9: text under drawings, several drawings (code written on branch `phase-9-text-and-drawings`, from `phase-8-drawing`; not yet built)
- [x] `NoteContent`: text parts with drawings between them; `Note.contentData`, `text` kept as all the text; phase 8 notes read from `drawingData`
- [x] Editor: a text field above, between and below the drawings; **Add Drawing** adds one at the end; tap or **Edit Drawing** opens one; **Delete Drawing** (confirmed) joins the texts around it
- [x] Card shows the first drawing; search and summaries use all the text; Insert at Top goes above the first text
- [x] Export: one PNG per drawing (`Name.png`, `Name (2).png`…), linked between the text parts; no name clashes between notes
- [x] Tests: `NoteContentTests`, several-drawing and phase 8 cases in `NoteEditingTests`, several-drawing export in `MarkdownExportTests`
- [ ] Build on a Mac and run the tests; a phase 8 store should migrate (new optional attribute)
- [ ] Check on the iPad: add two drawings, type above, between and below them, edit and clear one (texts join), delete one from the context menu, reopen the note, the card, a phase 8 note with a drawing
- [ ] Check on the Mac: the text parts and drawings show and can be edited; Delete Drawing
- [ ] Check the export: PNGs and links in order, on iCloud Drive
- [x] Insert at the cursor and move up / down: done in phase 10

### Phase 10: code snippets, photos, insert anywhere (code written on branch `phase-10-code-and-photos`, from `phase-9-text-and-drawings`; not yet built)
- [x] `NoteContent` attachments: drawings, photos and code snippets in any order; phase 9 content still read
- [x] Text parts on `NoteTextView` (UIKit / AppKit) to know the cursor; **Insert** menu puts a drawing, photo or code snippet at the cursor, splitting the text
- [x] Move Up / Move Down / Delete for every attachment
- [x] Code snippets: monospaced, no autocorrect, auto-closing `{ [ ( < " '`, step over, wrap selection, Backspace, Return indentation, Tab; Copy button
- [x] Photos from the system picker (up to 10), scaled to 2048 px JPEG, shown at page width and on cards
- [x] Export: photos as JPEGs, code as fenced code blocks, all in place
- [x] Tests: `CodeEditingTests`, `PhotoStorageTests`, insert / move / encoding in `NoteContentTests`, photo and code export
- [ ] Build on a Mac and run the tests
- [ ] Check on the iPad and iPhone: typing in the text parts (keyboard, Return, long text scrolls into view, Done), Insert at the cursor for each kind, code typing (pairs, Return, Backspace, undo), photos from the library and iCloud, Move and Delete, the card
- [ ] Check on the Mac: text parts look and behave like before (font, padding, Return), code snippets, Insert → Photo, Tab in code
- [ ] Check that a phase 9 note (drawings) opens and saves
- [ ] Maybe later: a language for code snippets (syntax colouring, ```` ```swift ```` in the export); photos full screen and from the camera; paste or drop images; photos and drawings as separate SwiftData records if notes get large

### Phase 11: text formatting (code written on branch `phase-11-text-formatting`, from `phase-10-code-and-photos`; not yet built)
- [x] Markdown in the note text, styled as you type: headings h1–h6, bulleted and numbered lists, strikethrough (`~~`), underline (`<u>`); marks dimmed
- [x] **Format** menu with keyboard shortcuts; commands toggle, work on the selected lines or text, and can be undone
- [x] Return continues a list (next number), Return on an empty item ends it
- [x] Cards show the formatting without the marks; export file names without marks; export keeps the Markdown
- [x] Tests: `MarkdownEditingTests`, `MarkdownStylingTests`
- [ ] Build on a Mac and run the tests
- [ ] Check on iPad, iPhone and Mac: each Format command (also with a selection over several lines), undo, typing in a heading and a list, Return in lists, the dimmed marks in light and dark mode, the card, Dynamic Type sizes
- [ ] Check the keyboard shortcuts in the Format menu (SwiftUI may only register shortcuts of menu items once the menu is shown) and that `Cmd+U` doesn't clash on the Mac
- [ ] Check typing with an input method (e.g. Japanese) still works (restyling is skipped while composing)
- [x] Highlight in six colors (`==` for yellow, `<mark style="background: …">` for the others), change or remove a highlight; shown on cards (tests: `HighlightTests`)
- [ ] Check highlights on every platform in light and dark mode, and in Obsidian after export
- [ ] Maybe later: hide the marks outside the line being edited; bold and italic; checklists (`- [ ]`); a keyboard toolbar on iPhone; colored dots in the Highlight menu (menus may draw symbols in one color)

### Later / ideas
- [ ] Apple Vision (visionOS) support
- [ ] Notepads (note groups) if wanted

## Decisions

- **SwiftData over a JSON file:** sorting, `@Query` and live UI updates come built in, and it scales to edit and delete.
- **Custom `MasonryLayout` instead of `LazyVGrid`:** SwiftUI has no built-in staggered grid, and a regular grid leaves gaps under short cards. The layout isn't lazy, so it measures every card. That's fine for local notes, but use a lazy approach if note counts grow into the thousands.
- **Xcode project made in Xcode's UI and committed:** XcodeGen needs Homebrew, which the school Macs don't have, so `project.yml` was removed. Change targets and build settings in Xcode on a Mac, not by hand-editing `project.xcproj` (exception: the one-line App Icon setting, added by hand with the user's OK after the Xcode change didn't save).
- **Native macOS SwiftUI over Mac Catalyst:** the views are plain SwiftUI, so a few `#if os` blocks are enough, and the app looks like a real Mac app.
- **Minimum column width 165 pt:** picked so the open iPhone Duo (about 835 pt of grid width) gets 4 columns instead of 5, while every iPhone in portrait, the folded Duo included, keeps 2. Anything from about 158 to 170 pt gives the same result on iPhone; iPads get one column fewer than at 150 pt.
- **Don't name model properties after `NSManagedObject` members:** SwiftData stores models with Core Data, and on iOS 26 and earlier a property called `updated` reads back Core Data's `isUpdated` flag (so the date was always 0). Avoid names like `updated`, `deleted`, `inserted`, `fault`, `description`, `hash` or `entity`. Dates end in `At` (`createdAt`, `updatedAt`).
- **No migration for the `created` / `updated` rename:** the app hasn't shipped, so `createdAt` / `updatedAt` are plain properties without `@Attribute(originalName:)`. A store saved by an older build (with `ZCREATED` / `ZUPDATED`) can't be migrated and the app crashes on launch (`fatalError` in `JustNotesApp`, Core Data error 134110). Delete and reinstall the app on any simulator or device that ran an older build. Once the app ships, every model rename needs `originalName` or a `VersionedSchema` migration.
- **Save right after every write:** call `modelContext.save()` after inserting or changing notes. SwiftData's autosave didn't run before the app was closed, so a new note was lost on relaunch.
- **Keep-style editor without a Save button:** matches Google Keep (and the Android app's save-on-back). The editor edits local `@State` copies and saves through `NoteEditing.save`, so an empty new note never reaches the store.
- **Size class decides the layout, not the device:** `horizontalSizeClass == .regular` picks the split view, so an iPad in narrow multitasking gets the iPhone layout. macOS has no size classes and always uses the split view.
- **The grid stays a grid in the split view:** the sidebar is wide enough for 2 masonry columns, so iPad keeps the Keep look instead of switching to a `List`.
- **iCloud prepared but off:** the free Apple account can't use iCloud, so phase 4 makes the model and store ready and keeps `CloudSync.isEnabled = false`. The store is set to `cloudKitDatabase: .none` while off, because SwiftData's default would start syncing by itself once an iCloud entitlement exists.
- **No sample notes in the app:** a fresh install starts empty, like a real notes app. This also avoids every synced device adding its own copy of the samples.
- **App icon from the Android launcher icon, generated by script:** the off-white background matches Android. iOS images are full squares without alpha (the system rounds the corners); the dark variant has a transparent background so the system draws its dark one; the tinted variant is grayscale. macOS images include the rounded square, margin and shadow, because macOS doesn't mask icons. Change the icon by editing the scripts and regenerating, not by hand.
- **Export to a folder the user picks:** works with a free Apple account (no iCloud entitlement needed) and the files can live outside the app, so they survive deleting it. The app's own iCloud Drive folder would need a paid account. iOS can't run timed exports in the background, so exports follow saves instead.
- **Export into a `JustNotes` subfolder with a manifest:** the app only deletes files it wrote itself, so picking a folder that already has files is safe.
- **Drawings exported as PNG, not inside the Markdown:** a separate image file is what every Markdown app can show; a base64 image inside the `.md` would make the text unreadable. White background so the picture reads in dark viewers too. The SHA-256 in the manifest keeps exports cheap, because they run after every save.
- **Markdown with front matter:** readable in any editor (and in Obsidian), and the `id` and dates allow an import later.
- **`nonisolated` export types:** the target uses `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so `MarkdownExport` and its value types are marked `nonisolated` to run off the main thread.
- **Appearance in `UserDefaults`, applied at the root:** `.preferredColorScheme` on the window's root view covers every screen and sheet; `nil` (System) follows the device. It's a per-device preference, so it won't sync with iCloud. **macOS uses `NSApp.appearance` instead:** a Mac window that `preferredColorScheme` made dark stayed dark after switching back to System (`nil`).
- **Apple Intelligence on device, not a cloud API:** free, private and offline, which fits the local-only app, and it works with a free developer account. The trade-off is a small model with a context window of about 4,096 tokens and only Apple Intelligence devices and languages; summarizing in parts covers long notes.
- **Summary isn't saved (yet):** the first version shows it in a sheet, so the data model, iCloud schema and Markdown export don't change. Insert at Top is how to keep one.
- **One drawing per note, stored as PencilKit data:** keeps the model simple (one optional attribute) and the drawing stays fully editable (strokes, not a picture). Drawings inside the text would need a rich-text editor. External storage keeps large drawings out of the database file.
- **Page grows downward, fixed width:** like Apple Notes. Scrolling in every direction makes drawings hard to find and to preview; a fixed width zoomed to fit keeps a drawing the same on every screen size.
- **Text and drawings as `NoteContent` in one attribute (phase 9):** text parts and drawings alternate, so the editor stays plain SwiftUI text fields with pictures between them; a rich-text editor with inline attachments would need UIKit/AppKit text views. One binary property list keeps the order and the drawings together without a second model and relationship (simpler for CloudKit). It's only saved when leaving the note, so rewriting it is cheap enough. Text-only notes don't use it at all, and `text` keeps all the text so search and cards don't decode it.
- **Text views on UIKit / AppKit (phase 10):** SwiftUI's `TextField` / `TextEditor` can't report or change the cursor before iOS 18 / macOS 15, and the app supports iOS 17.6 / macOS 14. Inserting at the cursor and the code snippets' auto-closing both need it, so text parts and code use `NoteTextView`. (Phase 9 added drawings at the end for this reason.)
- **Auto-closing only in code snippets:** in normal text it would get in the way (apostrophes, quotes in prose).
- **Photos scaled down and stored in the note:** 2048 px JPEG keeps a photo sharp at page width at a few hundred KB, and keeps the note self-contained (export, future sync). They live in `contentData` with the rest; the whole blob is rewritten on each save, which is fine for a few photos. If notes with many photos get slow, move attachments to their own SwiftData model.
- **Move Up / Down swaps attachments:** the text parts stay in place. Putting something at another place in the text is done by deleting it and inserting at the cursor.
- **Formatting as Markdown, styled live (phase 11, the user's choice):** the text stays plain Markdown, so search, summaries, the card text and the export need no conversion, and nothing in the stored model changes. The editor shows the marks dimmed instead of hiding them, which keeps the cursor simple. Rich text (like Apple Notes, no marks) was the other option: cleaner, but a much bigger change.
- **Highlights as `==…==` and `<mark style="background: …">`:** `==` is the common Markdown highlight (Obsidian, Typora, iA Writer) but has only one color, so the other colors use the HTML `<mark>` tag with an inline style, which Obsidian and VS Code show in color. Light CSS color names keep the tag readable in the editor and the exported file.
- **Underline as `<u>…</u>`:** Markdown has no underline; `__text__` means bold in most apps, and the HTML tag is shown as underline by Obsidian, GitHub and VS Code.
- **No drawing on the Mac:** macOS PencilKit can render drawings but has no canvas or tool picker; the Mac shows them read-only.

## Changelog

- **2026-12-10:** Highlights on `phase-11-text-formatting`: **Format → Highlight** colors the selected text yellow, green, blue, pink, purple or orange (`==text==` / `<mark style="background: …">`), changes or removes a highlight; the editor and cards show it as a see-through background. New `HighlightColor`, `MarkdownStyling.inlineSpans`, `MarkdownEditing.highlight` and `HighlightTests` (10). Written on Windows: **not built, run or tested yet**.

- **2026-12-10:** Phase 11 started on branch `phase-11-text-formatting` (from `phase-10-code-and-photos`): headings h1–h6, bulleted and numbered lists, underline and strikethrough in the note text, as Markdown styled while typing (marks dimmed), with a **Format** toolbar menu and keyboard shortcuts; Return continues and ends lists; cards show the formatting without marks. New `Editing/MarkdownStyling.swift`, `Editing/MarkdownEditing.swift`, edit requests and live styling in `NoteTextView`, and `MarkdownEditingTests` / `MarkdownStylingTests`. Written on Windows: **not built, run or tested yet**.

- **2026-12-08:** Phase 10 started on branch `phase-10-code-and-photos` (from `phase-9-text-and-drawings`): code snippets with IDE-style auto-closing of `{ [ ( < " '`, photos from the photo library, and inserting drawings, photos and code anywhere in the note at the cursor, with Move Up / Move Down / Delete. `NoteContent` now holds `NoteAttachment`s; the text parts use a new `NoteTextView` (UIKit / AppKit) so the cursor is known. New `Editing/`, `Photos/`, `CodeEditingTests`, `PhotoStorageTests` and more content and export tests. Written on Windows: **not built, run or tested yet**; the text views replace SwiftUI's fields, so typing, focus and keyboard behaviour need checking on every platform.

- **2026-12-08:** Phase 9 started on branch `phase-9-text-and-drawings` (from `phase-8-drawing`): text can go under a drawing, and a note can have several drawings with text between them. New `NoteContent` model and `Note.contentData` (phase 8 notes keep working and move over on their next save); the editor shows a text field above, between and below the drawings, **Add Drawing** adds one at the end, a drawing's context menu has **Edit Drawing** and **Delete Drawing**; the export writes one PNG per drawing linked in place. New `NoteContentTests` (11) and 8 more save and export tests. Written on Windows: **not built, run or tested yet**.

- **2026-12-08:** Drawings are exported: each note with a drawing gets a PNG with the same name next to its `.md` file, linked at the end of the Markdown (`![Drawing](Name.png)`). New `Export/DrawingPNG.swift` (white background, light mode, 2×, strips stitched so long drawings work); the manifest now stores a SHA-256 per drawing so PNGs are only rendered when the drawing changes (the old manifest format is still read); PNGs are removed with their drawing or note; the Export sheet mentions pictures. 10 new tests with a fake renderer; 63 tests pass; iPhone simulator and macOS build. Checked on the iPhone 18 Pro simulator, exporting to On My iPhone: `Drawing.md` links `Drawing.png` (1136 × 15932 px, a long drawing, seams invisible), the old manifest from yesterday was read and its stale files removed. Not checked: iCloud Drive, the Mac export (still needs User Selected File set to Read/Write), how Obsidian shows the link.

- **2026-12-08:** Fixed a crash on iPhone after **Done** on a long drawing (reported by the user, reproduced on the iPhone 18 Pro simulator): the page-width preview rendered the whole 768 pt page at 3× as one picture, 15876 px tall, and Metal refused it (`MTLTextureDescriptor has height (15876) greater than the maximum allowed size of 8192`). The crash also lost the drawing, because the note re-rendered before saving. Now the preview renders for its shown width (about half the pixels each way on iPhone) and in strips of at most 4096 px, so no single picture can reach the limit. 3 new tests (`renderScale`, `stripRects`); 53 tests pass; iPhone simulator and macOS build. Checked on the iPhone simulator: a drawing several screens long now saves and shows in the note and on the card without errors in the log. Not checked: a real iPhone, the iPad and the Mac after this change.

- **2026-12-08:** The note field now scrolls as one page: the note text and the drawing below it are in one `ScrollView` between the title and the "Edited" footer, like Apple Notes, instead of a text box plus a separate scroll box for the drawing. The text grows with its content (`TextField(axis: .vertical)` on iOS; a hidden-text-sized `TextEditor` on the Mac). Removed `DrawingStorage.pageAspectRatio`, the layout priority and the `fixedSize` workarounds. Checked on the iPad Air 13-inch simulator: typing with Return makes new lines and pushes the drawing down, the whole note scrolls with the title and footer fixed, a tap opens the drawing, and a swipe doesn't. Checked the Mac editor with off-screen renders (empty, 30 lines). iPad and macOS build; 50 tests pass. Not checked: typing past the bottom with the keyboard up (does the caret stay visible), iPhone, the Mac by hand.

- **2026-12-08:** Built and ran `phase-8-drawing` on the iPad Air 13-inch simulator (iPadOS 26.0): drawing with a finger, **Done**, the card preview and reopening the drawing all work. The drawing in the editor was small (cropped to the strokes, at most 180 pt, in the bottom-left corner), so the editor now shows it at the page width, keeping its size and place relative to the 768 pt page: about twice as big on a 13-inch iPad (`DrawingPreview(fillsPageWidth:)`, `DrawingStorage.renderRect`, `DrawingStorage.pageWidth` shared with the canvas). Cards are unchanged. 3 new tests; 51 tests pass; iPad simulator and macOS build. Then tested a long drawing (about 2.5 screens, drawn by scrolling the canvas with two fingers): the page grows as designed, but the note shrank the tall drawing again and overflowed (title under the toolbar, footer over the drawing), the card squeezed it into a thin strip, and scrolling the preview opened the drawing and drew a line. Fixed all three (see Architecture: aspect-ratio box with its own scroll, `fixedSize` title and footer, tap gesture; cards show the top part); checked on the simulator. `drawingSurvivesTheRoundTrip` now crashes in the temporary SwiftPM test runner inside `PKDrawing(strokes:)` (PencilKit saves preferences under the process's bundle ID, which the runner lacks; also without today's changes), so it's skipped there and needs the real test target; 50 tests pass. The build shows two Swift 6 concurrency warnings in phase 7's `SummaryPipeline` (`defaultChunkSize`, `SummaryAvailability`'s `Equatable`); not fixed. Not checked: Apple Pencil, iPhone, the Mac preview, dark mode.

- **2026-12-08:** Phase 8 started on branch `phase-8-drawing` (from `phase-7-summarize`): one Apple Pencil (PencilKit) drawing per note, drawn full screen with the system tool picker on iPhone and iPad, shown on cards and in the editor (view only on the Mac). The page grows downward as you draw and is zoomed to fit the screen width. New `Note.drawingData` (optional, external storage), `Drawing/` folder, drawing-aware save rules, export marks drawings, and 9 new tests. Written on Windows: **not built, run or tested yet**.

- **2026-12-08:** Phase 7 started on branch `phase-7-summarize` (from `main`): a **Summarize** button in the editor that summarizes the note on the device with Apple Intelligence (Foundation Models), in a sheet with Copy, Insert at Top and Try Again. Long notes are summarized in parts. New `Summary/SummaryPipeline.swift`, `Summary/NoteSummarizer.swift`, `Views/SummarySheet.swift` and `SummaryPipelineTests` (10 tests). Written on Windows: **not built, run or tested yet**; the Foundation Models calls are written from the iOS 26 API and may need small fixes for the SDK on the Mac.

- **2026-12-08:** Merged phases 2–6 and the Mac fixes into `main`. User tested: the app works on a real iPad Air (M3) with iPadOS 27; create, edit and delete work on iPhone, iPad and Mac; the split view is good; the icon shows (may be retouched later); export to an iCloud Drive folder works; light and dark mode work. Apple Vision support moved to Later. Still open: a test target, the Mac's User Selected File (Read/Write), iOS 17/18, and the date reset when migrating an old store.

- **2026-12-07:** Mac: **Done** in the editor no longer jumps into the search field (the window now ends editing first); the search field sits in the sidebar above the grid and is always expanded; picking Light / Dark / System cross-fades the window (0.3 s, no fade at launch). iOS and macOS build; 29 tests pass. An off-screen render shows the full-width search field at the top of the sidebar (the render can't draw the columns' content, so the grid isn't in it). Checked by the user on the Mac: Done, the always-expanded search with the grid under it, and the fade all work.

- **2026-12-07:** Mac editor: the title is now a rounded input box (card color, thin border, accent outline while focused, grey "Title" placeholder) where Return starts a new line and the box grows with the text. iPhone and iPad keep the `TextField(axis: .vertical)`. iOS and macOS build; 29 tests pass. Checked with off-screen renders of the real Mac editor (empty, one line, three wrapped lines): no clipping. Not checked by hand on the Mac: typing, Tab, and focus on a new note.

- **2026-12-07:** Mac toolbar: **Export** and **Appearance** now sit right next to **+** (`.primaryAction` on macOS, shared `moreToolbarItems` in `NotesListView`), and Appearance is an icon button with a drop-down (`Menu` + inline `Picker`) instead of a pop-up picker. iPhone and iPad keep both in the **⋯** menu (checked on the iPhone simulator: submenu with a checkmark on the current mode; dismissing the menu doesn't change it). Confirmed by the user's screenshot: the Mac Dock now shows the app icon and Dark works. iOS and macOS build; 29 tests pass. Not checked by eye: the new Mac toolbar.

- **2026-12-07:** A fresh install no longer gets the 8 sample notes: removed `SampleNotes.seedIfNeeded` and its call in `JustNotesApp`, and deleted `SampleNotesTests` (3 tests). `SampleNotes.make()` stays for SwiftUI previews. iOS and macOS build; 29 tests pass. Checked on the iPhone 18 Pro simulator: after uninstalling, a fresh install opens on "No notes yet". Existing installs keep their notes.

- **2026-12-07:** Mac fixes. Appearance: switching from Dark back to System kept the Mac window dark (SwiftUI's `preferredColorScheme(nil)` doesn't undo a forced scheme on macOS); macOS now sets `NSApp.appearance`, iOS still uses `preferredColorScheme`. New Mac-only test (32 tests pass); iOS and macOS build. Not yet checked on the Mac by eye. Icon: the Mac build has `AppIcon.icns` and every Mac size in `Assets.car`, but the Dock showed the generic icon, most likely LaunchServices' cached entry for the Xcode build path from before the icon was set; re-registered it with `lsregister -f`.

- **2026-12-07:** Added an in-app Appearance choice (System / Light / Dark) in the toolbar's **⋯** menu: new `Models/Appearance.swift`, applied with `.preferredColorScheme` at the app root and saved with `@AppStorage("appearance")`, plus `AppearanceTests` (3 tests). Fixed a flaky export test (`writesOneFilePerNote` picked `files[0]`, whose order depends on random ids when creation dates are equal). iOS and macOS build with 0 errors; all 31 tests pass. Checked on the iPhone 18 Pro simulator in dark mode: Light overrides it, System goes back to dark, and Light is kept after relaunch. Not checked: iPad, Mac, and the Export sheet in each mode.

- **2026-12-07:** Built and installed on a real iPad Air 11-inch (M3), iPadOS 26.7.3, from Xcode. Needed: Developer Mode on the iPad, a real bundle identifier (`com.danyilispaniukpersonalteam.JustNotes`, for Debug and Release), and the App Icon setting, which was missing, so the app had no icon (no `Assets.car`). Added `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` to `project.xcproj`; a simulator build now contains the icons. Not checked yet: the icon on the iPad after reinstalling, and the app itself on the iPad. Signing from a non-interactive shell fails with `errSecInternalComponent` (keychain), so device builds are done from Xcode.

- **2026-12-07:** Ran the phase 6 build on the iPhone 18 Pro simulator (iOS 27.2). Works: create (+ opens the editor with the title focused), edit (saves on back and moves the note to the top), delete from the long-press menu with the "Delete this note?" dialog, the editor shows a trash button and an "Edited …" footer, and export to On My iPhone (front matter, heading, manifest; a new note's file appears after saving and goes away after deleting). Found: opening the Nov 30 store migrated it but reset all notes' dates to the launch time (see Phase 4); it also still holds an empty "New note" made by phase 1's placeholder +. The export sheet shows an On My iPhone folder as "File Provider Storage/JustNotes". Not checked: search, deleting with the editor's trash button or Cmd+Delete, landscape, iPad, Mac, iCloud Drive folders.

- **2026-12-07:** Built the phase 6 branch (phases 2–6 together) on a Mac with Xcode 27: the iOS Simulator and macOS builds both have 0 errors and 0 compiler warnings. All 28 tests pass (5 suites), run as a temporary Swift package on macOS with the target's MainActor default isolation, since there is still no test target. Not done: running the app on a simulator or the Mac, setting App Icon, and switching User Selected File to Read/Write.

- **2026-12-06:** Phase 6 started on branch `phase-6-markdown-export` (from `phase-5-app-icon`): auto export of every note as a Markdown file into a folder the user picks, kept current after every save, with a settings sheet from the toolbar. New `Export/MarkdownExport.swift`, `Export/AutoExport.swift`, `Views/ExportSettingsView.swift` and 11 tests. Written on Windows: **not built, run or tested yet**, and the Mac app needs User Selected File set to Read/Write in Xcode.

- **2026-12-06:** Phase 5 started on branch `phase-5-app-icon`: added `AppIcon.appiconset` (iOS/iPadOS light, dark, tinted; macOS 16–512 @1x/@2x) drawn from the Android adaptive launcher icon, plus the generator scripts in `Tools/AppIcon`. Made on Windows: **not built yet**, and **App Icon** still has to be set to `AppIcon` in Xcode.

- **2026-12-06:** Phase 4 prepared on branch `phase-4-icloud-ready`, with sync **off**: `Note` is CloudKit-compatible (defaults on every property, `id` no longer unique), the new `NotesContainer` sets up the store for app, previews and tests with a `CloudSync.isEnabled` switch, and sample notes are skipped when sync is on. Two new tests. Steps to turn sync on are in Roadmap. Written on Windows: **not built or tested yet**.

- **2026-12-06:** Phase 3 started on branch `phase-3-delete-split-view`: delete with confirmation from the card context menu and from a trash button in the editor (`Cmd+Delete`), and a `NavigationSplitView` on iPad and Mac with the grid next to the editor. `NoteEditing` gained `delete`, and `save` now ignores deleted notes. Two new tests. Written on Windows: **not built, run or tested yet**.

- **2026-12-06:** Rebuilt `phase-2-create-edit` on top of the two Mac commits from 2026-11-30 (brought in from a ZIP of the Mac's repo). Phase 2 now uses `createdAt` / `updatedAt`, so it keeps the iOS 26 date fix. Dropped the phase 2 notes about the Swift Playgrounds package, which the Mac commits removed. Still **not built, run or tested** with phase 2.
- **2026-11-30:** Removed `@Attribute(originalName:)` from `createdAt` / `updatedAt`; they're plain `var`s now. Stores already on the new names work (iOS 26.0 iPhone 17 Pro, iOS 27.2 iPhone 18 Pro). A store still on `created` / `updated` (the iPhone Duo simulator) crashed on launch, so the app was deleted and reinstalled there; it now starts with the 8 sample notes and correct dates.
- **2026-11-30:** Renamed `Note.created` to `createdAt` to match `updatedAt`, with `@Attribute(originalName: "created")`. Existing notes on the iOS 26.0 and iOS 27.2 simulators migrated with their dates intact (same note counts, no zero dates); the 8 tests pass.
- **2026-11-30:** Set the app target's macOS minimum deployment from 26.6 to 14.0 (one value in `project.xcproj`, checked with `xcodebuild -showBuildSettings`). The macOS build has 0 errors and the built app's minimum is 14.0. Not done: running the Mac app, and testing on iOS 17 (skipped; needs a simulator download).
- **2026-11-30:** Fixed the iOS 26 date bug. `Note.updated` clashed with Core Data's own `updated` (`isUpdated`) flag, so it always read back as 0 (1. 1. 2001), while `created` was fine. Renamed it to `updatedAt` (at first with `@Attribute(originalName: "updated")`, removed later the same day). Checked on iOS 26.0 (iPhone 17 Pro) and iOS 27.2 (iPhone 18 Pro) simulators with existing data; the 8 tests still pass. Not checked: iOS 17 and 18.
- **2026-11-30:** Raised `MasonryLayout`'s minimum column width from 150 to 165 pt, so the open iPhone Duo shows 4 columns instead of 5. Checked on simulators: Duo open 4 columns, Duo closed 2, iPhone 18 Pro portrait 2 and landscape 4. Not checked: iPad, where the column count also drops by one in some sizes.
- **2026-11-30:** Checked the app on an iPhone Duo simulator. It needs the separate iOS 27.2 runtime build 24B91016s, downloaded with `xcodebuild -downloadPlatform iOS`; the older 27.2 build can't create one. Closed, the outer screen shows 2 columns; half-open and open, the app fills the inner screen with 5 columns and no black bars. An open note stays open when the phone folds. No code changes needed.
- **2026-11-30:** Built for the iPhone simulator with Xcode 27.2 (0 errors). Ran the 8 tests: all pass, but only in a temporary Swift package on macOS, since the Xcode project still has no test target. Checked the app on an iPhone 18 Pro simulator (iOS 27.2): masonry grid in portrait (2 columns) and landscape (4 columns), note detail, **+** and relaunch. Fixed **+**: the new note wasn't saved before the app closed, so it was lost on relaunch; it now calls `modelContext.save()`. Found a bug on iOS 26.0 where all dates show as 1. 1. 2001 (not fixed). Not checked: typing in search (the simulator doesn't accept typed text from here), iPad, macOS.
- **2026-11-30:** Removed the Swift Playgrounds package (`JustNotes.swiftpm`) and its `.gitignore` entries: building on the iPad in Playgrounds didn't work well enough to keep. Xcode on a Mac is the only way to build. Nothing else changed.
- **2026-11-19:** Added phase 4 (iCloud sync) and phase 5 (app icon) to the roadmap. The app icon item moved there from phase 1. Planning only, no code.

- **2026-11-19:** Phase 2 started on branch `phase-2-create-edit`: new `NoteEditorView` for creating and editing notes (save on back and when the app goes to the background, no Save button), `NoteEditing.save` save rules with `NoteEditingTests`, **+** now opens the editor, and cards hide an empty title. Removed the read-only `NoteDetailView`. Written on Windows: **not built, run or tested yet**, and the tests still need a test target.

- **2026-11-19:** Added macOS support to the same app target: `Color.cardBackground` replaces the UIKit-only card color, the inline title is iOS-only, the Mac window opens at 900 × 650, and **+** has `Cmd+N`. Written on Windows: **not built for macOS yet**. The macOS deployment target still needs lowering to 14.0, and visionOS still needs removing, both in Xcode.

- **2026-11-19:** Cards now size to their content like Google Keep: the title is always shown in full and the text takes 1 to 7 lines. Replaced `LazyVGrid` with a new staggered `MasonryLayout`, so cards pack without gaps. Written on Windows: **not built or checked in the simulator yet**.

- **2026-11-16:** Created `JustNotes.xcodeproj` in Xcode 27's UI (new `project.xcproj` format) and added `Assets.xcassets`; the app target builds. Removed `project.yml` and XcodeGen, and `.gitignore` now keeps the Xcode project in git and ignores `.DS_Store`. Not done: there is no test target yet, so tests haven't run, and the app target still lists macOS and visionOS.
- **2026-10-21:** Generated `JustNotes.xcodeproj` with XcodeGen on a Mac; the project builds with 0 errors and no code changes needed. Tests and the simulator checks are still to be run. Added `*.xcodeproj` to `.gitignore`, since the project is generated from `project.yml`.
- **2026-10-19:** Phase 1 code written: `Note` model, sample notes with one-time seeding, main page with grid, search and empty states, `NoteCard`, read-only `NoteDetailView`, placeholder **+** button, Swift Testing tests, and `project.yml`. Written on Windows: **not compiled, run or tested yet**. No app icon.
- **2026-10-19:** Created CLAUDE.md with the project description and the phase 1 plan. No app code yet.
