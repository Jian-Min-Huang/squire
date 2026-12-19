# AGENTS.md

## Build & Run

```bash
make build          # swift build -c release
make app            # build + bundle .app (signs with SquireDev cert or ad-hoc)
make run            # build + open app
make install        # build + copy to /Applications + create dist zip
make clean          # rm -rf .build, .app, dist
make icon           # render Resources/AppIcon.icns from Resources/AppIcon-source.png, masked to the macOS 26 icon shape (scripts/generate_icon.swift)
make data           # download pinned emojibase-data and CLDR annotations, verify shasums, regenerate Resources/emoji.json
swift scripts/age_clipboard_history.swift 2   # quit Squire first: moves clipboard history 2 days back, to test retention
```

## Architecture

Squire is a macOS menu bar app (LSUIElement) that gathers the four Alfred/Raycast features its author uses: voice input, Emoji Picker, Clipboard History and Snippets. Clipboard History, Snippets and Emoji & Symbols live here (Emoji & Symbols was the standalone `~/GitHub/jianminhuang/emoji-picker`); voice input (`~/GitHub/purefuncinc/PhemeMurmur`) is a separate app for now and will move in later. There is no launcher window: each feature has its own global shortcut. Clipboard History and Snippets share one panel, ⇧⌘V (the shortcut Alfred used, which Squire replaces); Emoji & Symbols is a grid panel on ⌃⌘Space.

Conventions are the sibling projects': Swift Package Manager (`swift-tools-version: 6.2`, Swift 6 strict concurrency, macOS 26), zero external dependencies, Apple frameworks only, no SwiftUI or storyboards, hand-built `.app` signed with a self-signed certificate so TCC grants survive rebuilds. Entry point is `Sources/Squire/main.swift`, which creates an `NSApplication` + `AppDelegate` directly. No unit tests yet (see `docs/architecture.md` §9 for how to add them and how this code was verified).

Design notes and decisions live in `docs/architecture.md` (Chinese).

### Targets

- **SquireKit** (Foundation) — shared by every feature: `Paths` (`~/.config/squire` for config and anything worth syncing, `~/Library/Application Support/Squire` (0700) for private data), `ConfigSupport` (strict decoding that names the key path, `JSONEdit` in-place edits that keep the user's formatting), `ErrorLog`, `Frecency`, `TextNormalizer`, `RelativeTime`, `JSONFileStore` (debounced saves, reload when changed on disk, never overwrites a file it couldn't parse, writes through symlinks).
- **ClipboardCore** (Foundation) — `ClipboardItem`/`ClipboardContent` (text, image, files), `ClipboardHistory` (dedup moves an item to the top, 5,000 unpinned items max, retention pruning, pinned kept forever), `ContentClassifier` (link, hex color, titles, stats), `ClipboardSearch` (filters, cached normalized text), `ClipboardSettings`.
- **EmojiCore** (Foundation) — from emoji-picker: `EmojiCatalog` (emoji.json, skin-tone variants resolve to their base emoji), `SkinTone` (`defaultTone` is a source constant), `EmojiSearch` (bilingual scoring, strong matches first, emoji before unused Other Symbols; `docs/architecture.md` has the table), `EmojiSectionBuilder`/`EmojiFilter` (Pinned, Frequently Used, categories), `GridNavigation` (8 columns), `EmojiUserData` (pins, custom keywords) and `EmojiUsage` (frecency), `EmojiPickerImport` (reads emoji-picker's `user-data.json`).
- **SnippetCore** (Foundation) — `Snippet`/`SnippetLibrary` (validation: a name, keywords unique, at most 48 characters, no whitespace), `SnippetUsage` (frecency, kept apart from the library so syncing snippets.json doesn't churn), `SnippetSearch`, `Placeholder` (Raycast syntax plus Alfred's `{clipboard:N}`), `KeywordMatcher`, `SnippetImport` (Raycast JSON), `SnippetSettings`.
- **Squire** (AppKit executable).

### App target

- **Feature** (`App/Feature.swift`) — what the app needs from a feature: menu title, symbol and items, a summary line, `accessibilityGranted()`, `willTerminate()`. `ProblemCenter` collects problems by context for the status line and icon and logs them. `ActionMenuItem` and `MenuStyle` build menus. A new feature (voice) adds a `Feature`, registers its shortcut in `AppDelegate.registerHotkeys`, and if it lists things in a panel, a `ListSource`.
- **ListSource / SearchPanelController** (`UI/`) — a reusable Raycast-style panel: search field, filter popup, sectioned list, detail pane, footer with Return's action (paste) and ⌘K. Sources supply sections for a query and filter, detail content, and `ItemAction`s with shortcuts; the controller merges same-id sections across sources (Pinned holds pinned snippets and pinned clipboard items). Keyboard handling follows emoji-picker: the search field keeps focus, arrows/Return/Tab/Esc arrive through `doCommandBy` (so Zhuyin composition works), ⌘/⌃ shortcuts through `SquirePanel.performKeyEquivalent`/`sendEvent`. Destructive actions with a `confirmation` need a second press within 3 s. Both ⌘K menus (here and in the emoji picker) take an `ActionMenuTracker` as delegate: with real key presses macOS 26 runs Paste on Return whatever item the arrows picked, so the tracker hands back the picked item.
- **SquirePanel / PanelHost** — borderless `.nonactivatingPanel` at floating level, on the screen under the mouse, hidden when it resigns key. The app being typed in stays frontmost.
- **HotkeyManager** — Carbon `RegisterEventHotKey`, several shortcuts, no permission needed; it swallows the key press, so ⌃⌘Space doesn't also open macOS's Emoji & Symbols viewer. Shortcuts are source constants in `AppDelegate` (`clipboardHotkey` ⇧⌘V, `snippetsHotkey` nil, `emojiHotkey` ⌃⌘Space).
- **KeyEventTap** — one shared listen-only CGEventTap (key down, flags changed, mouse down) for features that watch typing; needs Accessibility. Ignores events Squire posted itself (`PasteService.eventMarker`).
- **PasteService** — writes the clipboard and posts ⌘V; snippet and emoji pastes restore the previous clipboard 600 ms later if nothing else changed it; `copy` only writes it (the picker's Copy Unicode); `replaceTyped` deletes a typed keyword first and moves the caret back for `{cursor}`. Squire's own writes carry `com.jianminhuang.squire.own`, transient ones also `org.nspasteboard.TransientType`. Event sequences are serialized.
- **Features/Clipboard** — `ClipboardMonitor` polls `changeCount` every 0.5 s and skips concealed/transient/auto-generated types, ignored apps (password managers by default) and its own transient writes; text over 1 MB and images over 30 MB aren't kept. `ClipboardImageStore` keeps images as `<sha256>.png` (TIFF converted off the main thread) with cached thumbnails. `ClipboardFeature` owns the store, pruning (at launch and hourly) and the menu; `ClipboardListSource` is its panel content.
- **Features/Snippets** — `SnippetFeature` owns snippets.json (re-read when changed on disk), usage, pasting with placeholders, import/export and the menu. `SnippetExpander` matches keywords typed in other apps (only while an ASCII-capable input source is selected; buffer reset on clicks, arrows, ⌘/⌃ shortcuts and app switches; ignored while one of Squire's windows has keyboard focus, which a menu bar app's window can have without Squire being active). `SnippetEditorController` is the create/edit window. `SnippetListSource` is the panel content.
- **Features/Emoji** — `EmojiFeature` loads `emoji.json` from `Bundle.main` at launch, drops what this Mac can't draw (`EmojiRenderSupport`), owns `emoji-user-data.json` (`~/.config/squire`, syncable) and `emoji-usage.json` (Application Support), and on first launch imports `~/.config/emoji-picker/user-data.json` (left in place). `EmojiPickerController` is the grid panel on `SquirePanel`/`PanelHost` (not a `ListSource`); `EmojiCommand` holds its shortcuts. Return always pastes, as in ⇧⌘V; there is no `emoji` config section.
- **Emoji data** — `Resources/emoji.json` is generated by `scripts/build_emoji_data.swift` (`make data`) and committed, so builds need no network. `make app` copies it and `THIRD_PARTY_NOTICES.md` (emojibase MIT, Unicode License v3) into `Contents/Resources/`. Keep it out of SwiftPM `resources:` / `Bundle.module`: the hand-built `.app` would carry the resource bundle at its root and fail `codesign`.
- **AppConfig** — `~/.config/squire/config.json`: `clipboard.retention-days`, `clipboard.ignored-apps`, `snippets.auto-expand`. Read at launch, on every shortcut press and when the menu opens; a newly broken file is alerted once and the last good settings stay. Menu choices are written to the file and read back.
- **AppDelegate** — wires features together through closures (Clipboard's Save as Snippet opens the snippet editor; snippets' `{clipboard offset=N}` reads clipboard history) so features don't know each other's types; status menu; Accessibility prompt and polling.
- **LaunchAtLogin** — copied from emoji-picker: `SMAppService.mainApp`, falling back to a LaunchAgent plist (`com.jianminhuang.Squire`).
