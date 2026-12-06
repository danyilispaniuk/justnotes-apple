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

- **Model:** `Note` is a SwiftData `@Model` with `id: UUID`, `title`, `text`, `createdAt: Date`, `updatedAt: Date`. It's ready for iCloud sync: every property has a default value and nothing is unique, since CloudKit supports neither (plain properties; renamed from `created` / `updated` with no migration, see Decisions). `Note.matches(_:)` holds the search rule (case-insensitive on title or text, blank query matches all) so it can be unit-tested.
- **Storage:** `NotesContainer.make(syncEnabled:inMemory:)` (`Data/NotesContainer.swift`) is the one place the store is set up, for the app, `previewContainer` and the tests. With sync off it sets `cloudKitDatabase: .none`, so the store stays local even if an iCloud entitlement is added; with sync on it uses `.private(CloudSync.containerIdentifier)`. `JustNotesApp` passes the container with `.modelContainer(_:)`. Views read with `@Query` and write via `@Environment(\.modelContext)`.
- **Sample data:** `SampleNotes.seedIfNeeded(context:defaults:)` runs in `JustNotesApp.init`. It inserts the 8 sample notes once, only when the `didSeedSampleNotes` `UserDefaults` flag is unset and the store is empty, then sets the flag, so deleted samples never come back. Seeding is skipped when `CloudSync.isEnabled` is true, so new devices don't each add their own copy of the samples. Previews use the in-memory `previewContainer`.
- **Main page (`NotesListView`):** titled "Recent notes", `@Query` sorted by `updatedAt` descending, `.searchable` using `Note.matches`, a **+** toolbar button that pushes an empty `NoteEditorView` (`navigationDestination(isPresented:)`), and a Google Keep-style staggered grid (`MasonryLayout`, columns at least 165 pt wide, 12 pt spacing): 2 columns on iPhone in portrait, 4 in landscape and on the open iPhone Duo, more on iPad. Each card goes into the shortest column, so cards of different heights pack without gaps. `ContentUnavailableView` for no notes and for no search results. Long-press (iPhone, iPad) or right-click (Mac) on a card shows a **Delete** context menu.
- **Two layouts:** in compact width (iPhone, iPad in narrow multitasking) a `NavigationStack`: tapping a card pushes `NoteEditorView` via `navigationDestination(for: Note.self)`, and **+** pushes an empty one. In regular width (iPad) and always on macOS a `NavigationSplitView`: the grid is the sidebar column (320–640 pt wide), the editor is the detail column, and the selected card gets an accent border. The detail column shows the `EditorTarget` in `selection` (`.note(Note)` or `.new(UUID)`), with `.id(selection)` so switching notes makes a fresh editor (the old one saves as it disappears). With nothing selected it shows "No note selected". Changing the iPad window between widths switches layouts and drops the current selection.
- **Card (`NoteCard`):** the card's height follows its content, like Google Keep: the bold title is always shown in full, the text takes 1 to 7 lines, then the formatted `updatedAt` date, on a rounded `Color.cardBackground`. An empty title or empty text is hidden.
- **Editor (`NoteEditorView`):** one screen for new and existing notes, like Google Keep: a multi-line title field, a text editor with a "Note" placeholder, and an "Edited …" footer for existing notes. There's no Save button. Changes are saved when leaving the screen (`onDisappear`) and when the app leaves the foreground (`scenePhase`). A new note opens with the title focused, and **Done** hides the keyboard. A saved note has a **Delete** (trash) toolbar button, also `Cmd+Delete`. After deleting, the editor dismisses itself on iPhone or calls `onDelete` (which clears the selection) in the split view.
- **Delete:** always confirmed with the shared `deleteNoteConfirmation` dialog ("Delete this note?" / "This can't be undone.", `Views/DeleteNoteConfirmation.swift`), then `NoteEditing.delete`. From the grid, the note's editor is closed first and the delete runs on the next main-actor turn, so the editor never shows a deleted note.
- **Save rules (`NoteEditing.save`, `Models/NoteEditing.swift`):** kept out of the view so they can be tested. An empty new note is discarded. A new note with content is inserted. An unchanged note isn't touched, so its `updatedAt` date stays. A changed note gets the new values and `updatedAt = now`, which moves it to the top. An existing note cleared completely (title and text blank) is deleted, like Keep. "Blank" means only whitespace. `save` ignores a note that's already deleted, so an editor closing on a deleted note can't bring it back. Every write ends with `modelContext.save()` (see Decisions).
- **Auto export to Markdown (`Export/`):** the toolbar's **Export** button (`.secondaryAction`, in the overflow menu on iPhone) opens `ExportSettingsView`, where the user picks a folder once with `fileImporter` (any Files location: iCloud Drive, On My iPhone, a Mac folder). `AutoExport` (`@Observable`, passed with `.environment`) keeps the folder as a bookmark in `UserDefaults` (`exportFolderBookmark`; security-scoped on macOS) and exports after every `ModelContext.didSave` and once at launch. The export copies the notes into `ExportedNote` values on the main actor, then `MarkdownExport.writeToPickedFolder` writes them on a background task, one export after another, with file coordination. Files go into a `JustNotes` subfolder of the picked folder: one `.md` per note with front matter (`id`, `created`, `updated`), the title as `# heading`, then the text. The file name is the title (or the text's first line, or "Untitled"), with unsafe characters removed and at most 60 characters; same names get " 2", " 3" in creation order, ignoring case. A hidden `.justnotes-export.json` lists the files the app wrote, so files of deleted or renamed notes are removed and other files are never touched. Unchanged files aren't rewritten. Turning export off keeps the files.
- **Platform differences:** kept to `#if os(macOS)` / `#if os(iOS)` blocks. `Color.cardBackground` (`Views/Color+Platform.swift`) is `secondarySystemBackground` on iOS and `controlBackgroundColor` on macOS. The inline navigation title is iOS-only. On macOS the window opens at 900 × 650. **+** has the shortcut `Cmd+N` (also works with an iPad keyboard). Don't use UIKit/AppKit types outside these blocks.

## File layout

```
JustNotes.xcodeproj/         Xcode project (app target only for now)
JustNotes/
  Assets.xcassets            asset catalog (accent color, AppIcon)
  JustNotesApp.swift         app entry, model container, first-launch seeding
  Models/Note.swift          SwiftData model + search matching
  Models/NoteEditing.swift   save rules for the editor (create, update, discard, delete)
  Data/SampleNotes.swift     sample notes, seeding, preview container
  Data/NotesContainer.swift  store setup and the iCloud sync switch (`CloudSync.isEnabled`, off)
  Views/NotesListView.swift  main page (grid, search, + button, empty states, stack / split layouts)
  Views/NoteCard.swift       grid card
  Views/MasonryLayout.swift  staggered (masonry) grid layout
  Views/Color+Platform.swift colors that differ between iOS and macOS
  Views/NoteEditorView.swift new / edit note screen, with Delete
  Views/DeleteNoteConfirmation.swift  shared "Delete this note?" dialog
  Views/ExportSettingsView.swift      pick / change / turn off the export folder, last export status
  Export/MarkdownExport.swift  note → Markdown, file names, writing the folder (no SwiftUI, testable)
  Export/AutoExport.swift      remembered folder (bookmark) and running exports in the background
JustNotesTests/              not yet part of any Xcode target
  MarkdownExportTests.swift  Markdown contents, file names, writing and cleaning the folder
  NoteSearchTests.swift      search matching
  SampleNotesTests.swift     seeding runs once, only on an empty store
  NoteEditingTests.swift     editor save and delete rules
  NotesContainerTests.swift  local store works; duplicate ids allowed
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
- [ ] In Xcode, remove Apple Vision from the app's Supported Destinations (keep iPhone, iPad and Mac)
- [x] Set the macOS minimum deployment to 14.0
- [x] Build for macOS (0 errors; built app's minimum is macOS 14.0)
- [ ] Run on macOS (My Mac) and check the window, grid and `Cmd+N`
- [ ] Set a real bundle identifier (currently `devplaceholder...`) before running on a device
- [x] Check on the iPhone simulator (iPhone 18 Pro, iOS 27.2), portrait and landscape; relaunch keeps notes and doesn't re-seed
- [x] Check on an iPhone Duo simulator (iOS 27.2 build 24B91016s): closed, half-open and open
- [ ] Check on an iPad simulator, portrait and landscape
- [x] Fix dates on iOS 26 (every card showed 1. 1. 2001): renamed `updated` to `updatedAt`
- [ ] Check on iOS 17 and 18 (no simulators installed; iPhone 8 can't run iOS 17, use iPhone SE 2nd generation; the iOS 17 simulator is about a 7 GB download)

### Phase 2: create and edit (code written on branch `phase-2-create-edit`, not yet built)
- [x] New note screen (title + text): **+** opens an empty `NoteEditorView`
- [x] Edit note screen: tapping a card opens `NoteEditorView`; saves on back and when the app goes to the background; editing bumps `updatedAt` so the note moves to the top
- [x] Empty new notes are discarded; clearing an existing note deletes it (like Google Keep)
- [x] Tests for the save rules (`NoteEditingTests`)
- [ ] Build on a Mac, run the tests, and check create / edit / clear on iPhone, iPad and Mac

### Phase 3: delete and iPad layout (code written on branch `phase-3-delete-split-view`, not yet built)
- [x] Delete with confirmation: card context menu (long-press / right-click) and a trash button in the editor (`Cmd+Delete`)
- [x] Split view on iPad (regular width) and Mac: grid on the left, editor on the right, selected card highlighted
- [x] Tests: delete removes the note; saving a deleted note does nothing
- [ ] Build on a Mac, run the tests, and check delete and the split view on iPhone, iPad (portrait, landscape, Split View multitasking), iPhone Duo and Mac
- [ ] Check which layout the open iPhone Duo gets (regular width would mean the split view)
- No swipe-to-delete: swipe actions only work in a `List`, and the grid is a custom layout. The context menu replaces it.

### Phase 4: iCloud sync (prepared on branch `phase-4-icloud-ready`, switched off)
Sync needs a paid Apple Developer account or a school (Developer University Program) team: free accounts can't use iCloud. So the code is ready but off, and the app stays local until then.
- [x] Make `Note` CloudKit-compatible: no `@Attribute(.unique)` on `id`, a default value for every property
- [x] One store setup (`NotesContainer`) with a switch, `CloudSync.isEnabled` (now `false`), and an explicit local store while it's off
- [x] Sample notes: not added when sync is on
- [x] Tests: the local store works; duplicate ids are allowed (`NotesContainerTests`)
- [ ] Build on a Mac and run the tests. Removing the unique constraint and adding defaults changes the model: if an older build's store fails to open, delete and reinstall the app (see Decisions)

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

### Phase 5: app icon (images made on branch `phase-5-app-icon`, not yet built)
- [x] Make the icon from the Android app's newest artwork, the adaptive launcher icon (`../justnotes-android/app/src/main/res/drawable/ic_launcher_foreground.xml` on the `#F0EFEB` background), not the older `front.svg` / `justnotes-big.svg`
- [x] Add `JustNotes/Assets.xcassets/AppIcon.appiconset`: iOS/iPadOS 1024 × 1024 light, dark and tinted, and the macOS sizes 16 to 512 @1x/@2x
- [ ] In Xcode, target **General → App Icons and Launch Screen**, set **App Icon** to `AppIcon` (the project has no `ASSETCATALOG_COMPILER_APPICON_NAME` yet), then build
- [ ] Check it on the home screen (light, dark, tinted), in Settings and Spotlight, on iPad, and in the Mac Dock and Finder

### Phase 6: auto export to Markdown (code written on branch `phase-6-markdown-export`, not yet built)
- [x] Pick an export folder once (`fileImporter`), remembered as a bookmark
- [x] Export every note as a `.md` file into `<folder>/JustNotes` after every save and at launch; remove files of deleted notes
- [x] Settings sheet from the toolbar: folder, last export, Export Now, turn off
- [x] Tests: Markdown contents, file names, writing and cleaning the folder (`MarkdownExportTests`)
- [ ] On the Mac, in Xcode: target **Signing & Capabilities → App Sandbox → File Access → User Selected File**, change **Read Only** to **Read/Write** (now `ENABLE_USER_SELECTED_FILES = readonly`), or the Mac app can't write the files
- [ ] Build, run the tests, and check on iPhone (iCloud Drive and On My iPhone folders), iPad and Mac: create, edit, rename, delete, relaunch, and moving or deleting the folder
- [ ] Maybe later: import notes back from the `.md` files (the front matter `id` makes it possible)

### Later / ideas
- [ ] Notepads (note groups) if wanted

## Decisions

- **SwiftData over a JSON file:** sorting, `@Query` and live UI updates come built in, and it scales to edit and delete.
- **Custom `MasonryLayout` instead of `LazyVGrid`:** SwiftUI has no built-in staggered grid, and a regular grid leaves gaps under short cards. The layout isn't lazy, so it measures every card. That's fine for local notes, but use a lazy approach if note counts grow into the thousands.
- **Xcode project made in Xcode's UI and committed:** XcodeGen needs Homebrew, which the school Macs don't have, so `project.yml` was removed. Change targets and build settings in Xcode on a Mac, not by hand-editing `project.xcproj`.
- **Native macOS SwiftUI over Mac Catalyst:** the views are plain SwiftUI, so a few `#if os` blocks are enough, and the app looks like a real Mac app.
- **Minimum column width 165 pt:** picked so the open iPhone Duo (about 835 pt of grid width) gets 4 columns instead of 5, while every iPhone in portrait, the folded Duo included, keeps 2. Anything from about 158 to 170 pt gives the same result on iPhone; iPads get one column fewer than at 150 pt.
- **Don't name model properties after `NSManagedObject` members:** SwiftData stores models with Core Data, and on iOS 26 and earlier a property called `updated` reads back Core Data's `isUpdated` flag (so the date was always 0). Avoid names like `updated`, `deleted`, `inserted`, `fault`, `description`, `hash` or `entity`. Dates end in `At` (`createdAt`, `updatedAt`).
- **No migration for the `created` / `updated` rename:** the app hasn't shipped, so `createdAt` / `updatedAt` are plain properties without `@Attribute(originalName:)`. A store saved by an older build (with `ZCREATED` / `ZUPDATED`) can't be migrated and the app crashes on launch (`fatalError` in `JustNotesApp`, Core Data error 134110). Delete and reinstall the app on any simulator or device that ran an older build. Once the app ships, every model rename needs `originalName` or a `VersionedSchema` migration.
- **Save right after every write:** call `modelContext.save()` after inserting or changing notes. SwiftData's autosave didn't run before the app was closed, so a new note was lost on relaunch.
- **Keep-style editor without a Save button:** matches Google Keep (and the Android app's save-on-back). The editor edits local `@State` copies and saves through `NoteEditing.save`, so an empty new note never reaches the store.
- **Size class decides the layout, not the device:** `horizontalSizeClass == .regular` picks the split view, so an iPad in narrow multitasking gets the iPhone layout. macOS has no size classes and always uses the split view.
- **The grid stays a grid in the split view:** the sidebar is wide enough for 2 masonry columns, so iPad keeps the Keep look instead of switching to a `List`.
- **iCloud prepared but off:** the free Apple account can't use iCloud, so phase 4 makes the model and store ready and keeps `CloudSync.isEnabled = false`. The store is set to `cloudKitDatabase: .none` while off, because SwiftData's default would start syncing by itself once an iCloud entitlement exists.
- **No sample notes with sync:** each device would otherwise add its own 8 samples on first launch, and they'd all sync. Without sync, seeding works as before.
- **App icon from the Android launcher icon, generated by script:** the off-white background matches Android. iOS images are full squares without alpha (the system rounds the corners); the dark variant has a transparent background so the system draws its dark one; the tinted variant is grayscale. macOS images include the rounded square, margin and shadow, because macOS doesn't mask icons. Change the icon by editing the scripts and regenerating, not by hand.
- **Export to a folder the user picks:** works with a free Apple account (no iCloud entitlement needed) and the files can live outside the app, so they survive deleting it. The app's own iCloud Drive folder would need a paid account. iOS can't run timed exports in the background, so exports follow saves instead.
- **Export into a `JustNotes` subfolder with a manifest:** the app only deletes files it wrote itself, so picking a folder that already has files is safe.
- **Markdown with front matter:** readable in any editor (and in Obsidian), and the `id` and dates allow an import later.
- **`nonisolated` export types:** the target uses `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, so `MarkdownExport` and its value types are marked `nonisolated` to run off the main thread.
- **Seeding flag in `UserDefaults`:** seeding checks both the flag and an empty store, so samples are added only on the very first launch.

## Changelog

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
