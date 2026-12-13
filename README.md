# Squire

A macOS menu bar app with the Alfred/Raycast features I actually use. This version has **Clipboard History** and **Snippets**, together in one panel on ⇧⌘V. Voice input ([PhemeMurmur](../../purefuncinc/PhemeMurmur)) and the [Emoji Picker](../emoji-picker) will join later, each with its own shortcut.

Pure AppKit, zero dependencies, macOS 26.

## First Run

1. `make app && open Squire.app` (or `make install`).
2. Grant **Accessibility** when asked (System Settings → Privacy & Security → Accessibility). Squire needs it to paste into other apps and to expand snippet keywords. Without it, Squire still records the clipboard, and Return copies instead of pasting.
3. Coming from Alfred: turn off Alfred's **Clipboard History** and **Snippets** features (Alfred Preferences → Features), so ⇧⌘V and keywords aren't handled twice. Then use **Snippets → Import from Alfred** in Squire's menu.

## The ⇧⌘V Panel

- With an empty search: **Pinned** (snippets and clipboard items) on top, then **Clipboard History**, most recent first.
- Typing searches both: the best-matching snippets (up to 5) come first, then matching clipboard items.
- **Tab / ⇧Tab** cycles the filter: All → Snippets → Text → Images → Files → Links → Colors → Pinned. ⌘P opens the filter menu.

| Key | Action |
|---|---|
| Return | Paste into the app you came from (or Copy, see Primary Action) |
| ⌘Return | The other one |
| ⌘1 … ⌘9 | Paste the 1st … 9th item |
| ⌘K | All actions for the selected item |
| ⇧⌘P | Pin / Unpin |
| ⌃X | Delete (snippets ask for a second press) |
| ⌃⇧X | Delete all unpinned clipboard items (press twice) |
| ⌘O | Open link in browser, show files in Finder, open image in Preview |
| ⌘S | Save clipboard text as a snippet |
| ⌘E / ⌘D | Edit / Duplicate snippet |
| ⌘N | New snippet |
| Esc | Clear the search, then close |

## Clipboard History

- Keeps text, images and files, with the app they came from. Copying the same thing again moves it to the top.
- Kept for 30 days by default (menu: **Clipboard History → Keep History For**). Pinned items are kept forever.
- Not recorded: passwords and other content apps mark as concealed or transient, anything copied from the apps in `ignored-apps` (Keychain Access, Passwords, 1Password and Bitwarden by default), text over 1 MB, images over 30 MB.
- **Pause Recording** in the menu stops recording until you turn it back on or Squire restarts.
- History is stored in `~/Library/Application Support/Squire/` (readable only by you), not in the synced config folder.

## Snippets

Create them from the menu (**Snippets → Create Snippet…**), with ⌘N in the panel, or with ⌘S on a clipboard item. A snippet has a name, an optional **keyword**, and text with optional placeholders.

Type a keyword in any app and it is replaced by the snippet. Keywords work while an ASCII input source (ABC) is selected. With Zhuyin or Pinyin active, switch to ABC first (e.g. with Caps Lock). Turn expansion off with **Snippets → Expand Keywords as You Type**.

Placeholders use Raycast's syntax (the editor's **Insert Placeholder** menu lists them):

| Placeholder | Becomes |
|---|---|
| `{clipboard}` | Current clipboard text; `{clipboard offset=1}` (or Alfred's `{clipboard:1}`) the one before |
| `{cursor}` | Where the caret ends up after pasting |
| `{date}` `{time}` `{datetime}` `{day}` | Now; options `format="yyyy-MM-dd"`, `style="short\|medium\|long\|full"`, `offset="+3d"` (units `y M w d h m s`, e.g. `-1w 2d`) |
| `{uuid}` | A new UUID |
| `{snippet name="Other"}` | Another snippet's text |

Any placeholder also takes modifiers: `{clipboard | uppercase}`, `lowercase`, `trim`, `percent-encode`, `json-stringify`. Anything that isn't a valid placeholder stays as typed.

Snippets live in `~/.config/squire/snippets.json`, so the file can be synced (a symlink into Dropbox works). Squire picks up changes made to it on disk. **Import from File…** reads Raycast's export format (and Squire's own file), and **Export to File…** writes Raycast's format.

## Configuration

`~/.config/squire/config.json`, created on first launch. The menu changes it too. Unknown keys and bad values are reported with their key path, and Squire keeps its last working settings until the file is fixed.

```json
{
    "primary-action": "paste",
    "clipboard": {
        "retention-days": 30,
        "ignored-apps": ["com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password", "com.bitwarden.desktop"]
    },
    "snippets": {
        "auto-expand": true
    }
}
```

| Key | Values |
|---|---|
| `primary-action` | `paste` or `copy`: what Return does (⌘Return does the other) |
| `clipboard.retention-days` | 1–3650 |
| `clipboard.ignored-apps` | Bundle IDs whose copies are never recorded |
| `snippets.auto-expand` | Expand keywords as you type |

Shortcuts are constants in `Sources/Squire/App/AppDelegate.swift`: `clipboardHotkey` (⇧⌘V) and `snippetsHotkey` (none; set one to open the panel on the Snippets filter). Errors are logged to `~/.config/squire/error.log` (kept 7 days).

## Build Requirements

- macOS 26
- Xcode Command Line Tools (Swift 6.2)

## Install

```bash
make install   # copies Squire.app to /Applications and opens it
```

The first `make app` creates a self-signed code-signing certificate named `SquireDev` in your login keychain, so the Accessibility permission survives rebuilds. Without it the app is signed ad hoc and macOS may ask again after each build.
