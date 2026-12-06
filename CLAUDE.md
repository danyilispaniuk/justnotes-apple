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

- **Model:** `Note` is a SwiftData `@Model` with `id: UUID` (unique), `title`, `text`, `createdAt: Date`, `updatedAt: Date` (plain properties; renamed from `created` / `updated` with no migration, see Decisions). `Note.matches(_:)` holds the search rule (case-insensitive on title or text, blank query matches all) so it can be unit-tested.
- **Storage:** `JustNotesApp` creates a `ModelContainer(for: Note.self)` and passes it with `.modelContainer(_:)`. Views read with `@Query` and write via `@Environment(\.modelContext)`.
- **Sample data:** `SampleNotes.seedIfNeeded(context:defaults:)` runs in `JustNotesApp.init`. It inserts the 8 sample notes once, only when the `didSeedSampleNotes` `UserDefaults` flag is unset and the store is empty, then sets the flag, so deleted samples never come back. Previews use the in-memory `previewContainer`.
- **Main page (`NotesListView`):** titled "Recent notes", `@Query` sorted by `updatedAt` descending, `.searchable` using `Note.matches`, a **+** toolbar button that pushes an empty `NoteEditorView` (`navigationDestination(isPresented:)`), and a Google Keep-style staggered grid (`MasonryLayout`, columns at least 165 pt wide, 12 pt spacing): 2 columns on iPhone in portrait, 4 in landscape and on the open iPhone Duo, more on iPad. Each card goes into the shortest column, so cards of different heights pack without gaps. `ContentUnavailableView` for no notes and for no search results. Long-press (iPhone, iPad) or right-click (Mac) on a card shows a **Delete** context menu.
- **Two layouts:** in compact width (iPhone, iPad in narrow multitasking) a `NavigationStack`: tapping a card pushes `NoteEditorView` via `navigationDestination(for: Note.self)`, and **+** pushes an empty one. In regular width (iPad) and always on macOS a `NavigationSplitView`: the grid is the sidebar column (320–640 pt wide), the editor is the detail column, and the selected card gets an accent border. The detail column shows the `EditorTarget` in `selection` (`.note(Note)` or `.new(UUID)`), with `.id(selection)` so switching notes makes a fresh editor (the old one saves as it disappears). With nothing selected it shows "No note selected". Changing the iPad window between widths switches layouts and drops the current selection.
- **Card (`NoteCard`):** the card's height follows its content, like Google Keep: the bold title is always shown in full, the text takes 1 to 7 lines, then the formatted `updatedAt` date, on a rounded `Color.cardBackground`. An empty title or empty text is hidden.
- **Editor (`NoteEditorView`):** one screen for new and existing notes, like Google Keep: a multi-line title field, a text editor with a "Note" placeholder, and an "Edited …" footer for existing notes. There's no Save button. Changes are saved when leaving the screen (`onDisappear`) and when the app leaves the foreground (`scenePhase`). A new note opens with the title focused, and **Done** hides the keyboard. A saved note has a **Delete** (trash) toolbar button, also `Cmd+Delete`. After deleting, the editor dismisses itself on iPhone or calls `onDelete` (which clears the selection) in the split view.
- **Delete:** always confirmed with the shared `deleteNoteConfirmation` dialog ("Delete this note?" / "This can't be undone.", `Views/DeleteNoteConfirmation.swift`), then `NoteEditing.delete`. From the grid, the note's editor is closed first and the delete runs on the next main-actor turn, so the editor never shows a deleted note.
- **Save rules (`NoteEditing.save`, `Models/NoteEditing.swift`):** kept out of the view so they can be tested. An empty new note is discarded. A new note with content is inserted. An unchanged note isn't touched, so its `updatedAt` date stays. A changed note gets the new values and `updatedAt = now`, which moves it to the top. An existing note cleared completely (title and text blank) is deleted, like Keep. "Blank" means only whitespace. `save` ignores a note that's already deleted, so an editor closing on a deleted note can't bring it back. Every write ends with `modelContext.save()` (see Decisions).
- **Platform differences:** kept to `#if os(macOS)` / `#if os(iOS)` blocks. `Color.cardBackground` (`Views/Color+Platform.swift`) is `secondarySystemBackground` on iOS and `controlBackgroundColor` on macOS. The inline navigation title is iOS-only. On macOS the window opens at 900 × 650. **+** has the shortcut `Cmd+N` (also works with an iPad keyboard). Don't use UIKit/AppKit types outside these blocks.

## File layout

```
JustNotes.xcodeproj/         Xcode project (app target only for now)
JustNotes/
  Assets.xcassets            asset catalog (accent color; app icon still to add)
  JustNotesApp.swift         app entry, model container, first-launch seeding
  Models/Note.swift          SwiftData model + search matching
  Models/NoteEditing.swift   save rules for the editor (create, update, discard, delete)
  Data/SampleNotes.swift     sample notes, seeding, preview container
  Views/NotesListView.swift  main page (grid, search, + button, empty states, stack / split layouts)
  Views/NoteCard.swift       grid card
  Views/MasonryLayout.swift  staggered (masonry) grid layout
  Views/Color+Platform.swift colors that differ between iOS and macOS
  Views/NoteEditorView.swift new / edit note screen, with Delete
  Views/DeleteNoteConfirmation.swift  shared "Delete this note?" dialog
JustNotesTests/              not yet part of any Xcode target
  NoteSearchTests.swift      search matching
  SampleNotesTests.swift     seeding runs once, only on an empty store
  NoteEditingTests.swift     editor save and delete rules
```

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

### Phase 4: iCloud sync
- [ ] Sync notes between the user's iPhone, iPad and Mac through iCloud, using SwiftData's built-in CloudKit support (private database, no own backend)
- [ ] Make `Note` CloudKit-compatible: remove `@Attribute(.unique)` from `id` (CloudKit doesn't support unique constraints) and give every property a default value
- [ ] Add the iCloud (CloudKit) and Background Modes → Remote notifications capabilities in Xcode, with a CloudKit container such as `iCloud.com.danyilispaniuk.justnotes`
- [ ] Keep working offline and without an iCloud account: notes stay local and sync when possible
- [ ] Decide how sample-note seeding behaves with sync, so samples aren't added again on each new device
- [ ] Test on two devices signed in to the same iCloud account
- Needs a paid Apple Developer account (CloudKit isn't available with a free account), a real bundle identifier, and Xcode on a Mac.
- CloudKit needs every property to have a default value. Adding them to `Note` is a model change, so this is the point to add a `VersionedSchema` migration if the app has shipped by then (see Decisions).

### Phase 5: app icon
- [ ] Make the icon from the Android app's artwork (`../justnotes-android/justnotes-big.svg` / `justnotes-big.png`)
- [ ] Add it to `JustNotes/Assets.xcassets` as `AppIcon` (a single 1024 × 1024 image, plus dark and tinted variants if wanted) and set it for iOS, iPadOS and macOS
- [ ] Check it on the home screen, in the Dock and in Settings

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
- **Seeding flag in `UserDefaults`:** seeding checks both the flag and an empty store, so samples are added only on the very first launch.

## Changelog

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
