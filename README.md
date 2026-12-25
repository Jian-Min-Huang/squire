<p align="center"><img src="docs/icon.png" width="128" alt="Squire app icon"></p>

<h1 align="center">Squire</h1>

A macOS menu bar app with the Alfred/Raycast features I actually use: **Clipboard History**, **Snippets**, **Emoji & Symbols** and **Voice Input**.

Pure AppKit, zero dependencies, macOS 26.

## Build Requirements

- macOS 26
- Xcode Command Line Tools (Swift 6.2)

## First Run

1. `make clean && make install`: builds Squire, copies it to `/Applications` and opens it.
2. Grant **Accessibility** when asked (System Settings → Privacy & Security → Accessibility). Squire needs it to paste into other apps, to expand snippet keywords and to notice the voice input key. Without it, Squire still records the clipboard, and Return asks for the permission instead of pasting.
3. The first time you press Right Shift, macOS asks for the **Microphone**. Allow it and press Right Shift again.

## The ⇧⌘V Panel

- With an empty search: **Pinned** (snippets and clipboard items) on top, then **Clipboard History**, most recent first.
- Typing searches both: the best-matching snippets (up to 3) come first, then matching clipboard items.
- Filters, in Tab order: All → Snippets → Text → Images → Files → Links → Colors → Pinned.

Keys for any item:

| Key | Action |
| ---- | ------ |
| Return | Paste into the app you came from |
| ⌘1 … ⌘9 | Paste the 1st … 9th item |
| ⌘K | All actions for the selected item |
| ⇧⌘P | Pin / Unpin |
| ⌃X | Delete (snippets ask for a second press) |
| Tab / ⇧Tab, ⌘P | Next / previous filter, filter menu |
| Esc | Clear the search, then close |

Keys for clipboard items or snippets only:

| Key | Action |
| ---- | ------ |
| ⌘O | Clipboard item: open a link in the browser, an image in Preview, files in Finder |
| ⌘S | Clipboard text: save as a snippet |
| ⌘E / ⌘D | Snippet: edit / duplicate |
| ⌘N | New snippet |

## Clipboard History

- Keeps text, images and files, with the app they came from. Copying the same thing again moves it to the top.
- Kept for 30 days by default (menu: **Clipboard History → Keep History For**). Pinned items are kept forever.
- Passwords aren't recorded: Squire skips passwords and other content apps mark as concealed or transient, and anything copied from the apps in `ignored-apps` (Keychain Access, Passwords, 1Password and Bitwarden by default).
- Size limits: text over 1 MB and images over 30 MB aren't recorded.
- **Pause Recording** in the menu stops recording until you turn it back on or Squire restarts.
- History is stored in `~/Library/Application Support/Squire/` (readable only by you), not in the synced config folder.

## Snippets

Create them from the menu (**Snippets → Create Snippet…**), with ⌘N in the panel, or with ⌘S on a clipboard item. A snippet has a name, an optional **keyword**, and text with optional placeholders.

Type a keyword in any app and it is replaced by the snippet. Keywords work while an ASCII input source (ABC) is selected. With Zhuyin or Pinyin active, switch to ABC first (e.g. with Caps Lock). Turn expansion off with **Snippets → Expand Keywords as You Type**.

Placeholders use Raycast's syntax, and Alfred's colon forms work too. The editor's **Insert Placeholder** menu inserts each kind:

| Placeholder | Becomes |
| --- | --- |
| `{clipboard}` | Current clipboard text; `{clipboard offset=1}` (or `{clipboard:1}`) the one before |
| `{cursor}` | Where the caret ends up after pasting (only the first one counts) |
| `{date}` `{time}` `{datetime}` | Now; options `format="yyyy-MM-dd"`, `style="short\|medium\|long\|full"`, `offset="+3d"`; colon forms `{date:short}`, `{date:EEEE}` |
| `{day}` | Today's weekday (full name); options `format`, `offset` |
| `{uuid}` | A new UUID |
| `{snippet name="Other"}` (or `{snippet:Other}`) | Another snippet's text, nested up to 5 levels |

`offset` units are `y M w d h m s` (`M` months, `m` minutes), and it can have several parts; a sign carries to every part after it, so `-1w 2d` is 9 days back. A value without spaces needs no quotes: `{date format=yyyy-MM-dd}`.

Any placeholder also takes the modifiers `uppercase`, `lowercase`, `trim`, `percent-encode` and `json-stringify`, chained with `|`: `{clipboard | trim | uppercase}`. Anything that isn't a valid placeholder stays as typed, and so does a placeholder with a misspelled option or modifier, so a typo shows up in the output.

Snippets live in `~/.config/squire/snippets.json`, so the file can be synced (a symlink into Dropbox works). Squire picks up changes made to it on disk. **Import from File…** reads Raycast's export format (and Squire's own file), and **Export to File…** writes Raycast's format.

## Emoji & Symbols

Press **⌃⌘Space** in any app, type in English or 繁體中文 (`heart`, `讚`, `:joy:`, `cmd` → ⌘, `箭頭` → →), move with the arrow keys and press **Return** to paste. Besides emoji there are about 1,300 **Other Symbols**: arrows, math, currency, shapes and Mac key symbols, listed after the emoji when both match as well. macOS's own Emoji & Symbols viewer, which shares the shortcut, doesn't open while Squire runs.

With an empty search the grid starts with **Pinned** and **Frequently Used** (frequency halves every 7 days), then the categories.

| Key | Action |
| --- | --- |
| Return | Paste into the app you came from |
| ⌘K | All actions for the selected emoji (also Reset Ranking, Copy All Emoji in a section) |
| ⌘. | Pin / Unpin |
| ⌥⌘↑ / ⌥⌘↓ | Move a pin up / down |
| ⌘E | Edit custom keywords (comma separated; Return saves, Esc cancels), e.g. `lgtm` → 👍 |
| ⌥⇧⌘C | Copy the Unicode code points (`U+1F44D`) |
| Tab / ⇧Tab, ⌘P | Next / previous category, category menu |
| Esc | Clear the search, then close |

Like a snippet, a pasted emoji is typed rather than copied: the clipboard gets its previous contents back and clipboard history doesn't record it. Copy Unicode is a real copy.

Pins and custom keywords live in `~/.config/squire/emoji-user-data.json`, which can be synced; ranking lives in `~/Library/Application Support/Squire/emoji-usage.json`. Skin tone: edit `SkinTone.defaultTone` in `Sources/EmojiCore/SkinTone.swift` and rebuild.

## Voice Input

Press **Right Shift** in any app, speak, and press it again: the recording is transcribed and pasted where you were typing. **Esc** cancels a recording. While recording the menu bar icon turns into a red record button, and a blue speech bubble while transcribing.

- **Provider** (menu: **Voice Input → Provider**): `Apple` is macOS's on-device speech recognition, free and offline (the first use of a language downloads its model). Any other provider is an OpenAI account: choosing one without a key asks for it, and the key is kept in the login keychain (service `com.jianminhuang.Squire`), never in config.json. Add an entry per key to use several.
- **Prompt**: the template sets the spoken language and, optionally, a `prompt` that rewrites the transcript with an LLM (OpenAI only): `zh_TW-en_US` translates to English, `zh_TW-Cleanup` removes filler words and resolves spoken self-corrections. Templates with a prompt are greyed out while Apple is the provider.
- **Voice Commands**: spoken formatting, each turned on separately: 換一行 (new line), 空一行 (blank line), 分隔線 (divider), 第一點…第十點 (numbered points). They apply before the prompt, so a translation keeps the dictated structure.
- **Hotkey**: Right Shift, Right Option, Right Control, Right Command or Fn / Globe. The key still reaches the app you're in, so pick one you don't use for typing.

The transcript stays on the clipboard and in clipboard history, so if it was pasted in the wrong place you can paste it again from ⇧⌘V. Recordings under half a second are dropped.

## Configuration

`~/.config/squire/config.json`, created on first launch. The menu changes it too. Unknown keys and bad values are reported with their key path, and Squire keeps its last working settings until the file is fixed.

```json
{
    "clipboard": {
        "retention-days": 30,
        "ignored-apps": ["com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password", "com.bitwarden.desktop"]
    },
    "snippets": {
        "auto-expand": true
    },
    "voice": {
        "providers": { "Apple": { "active": true }, "OpenAI": {} },
        "prompt-templates": {
            "zh_TW": { "active": true, "language": "zh" },
            "zh_TW-en_US": { "language": "zh", "prompt": "Translate the input text to English. …" }
        },
        "hotkey": "right-shift",
        "prefix": "",
        "voice-commands": ["new-line", "numbered-points"]
    }
}
```

| Key | Values |
| --- | --- |
| `clipboard.retention-days` | 1–3650 |
| `clipboard.ignored-apps` | Bundle IDs whose copies are never recorded |
| `snippets.auto-expand` | Expand keywords as you type |
| `voice.providers` | Provider name → `{}`; the **Provider** menu lists exactly these. `"Apple"` is on-device; any other name is an OpenAI account whose key is in the keychain under that name. `"active": true` marks the one in use (otherwise the first by name) |
| `voice.prompt-templates` | Template name → `{ "language": "zh", "prompt": "…" }`; `language` is ISO-639-1 (omit to detect it), `prompt` post-processes with OpenAI. `"active": true` marks the one in use (otherwise `zh_TW`) |
| `voice.hotkey` | `right-shift`, `right-option`, `right-control`, `right-command` or `fn` |
| `voice.prefix` | Text put before every transcript |
| `voice.voice-commands` | Which of `new-line`, `blank-line`, `divider`, `numbered-points` are on |

Emoji & Symbols has no settings in the file. An active prompt template with a `prompt` needs an OpenAI provider; Squire reports the pairing with Apple like any other mistake. Apart from `voice.hotkey`, shortcuts are constants in `Sources/Squire/App/AppDelegate.swift`: `clipboardHotkey` (⇧⌘V), `snippetsHotkey` (none; set one to open the panel on the Snippets filter) and `emojiHotkey` (⌃⌘Space). Errors are logged to `~/.config/squire/error.log` (kept 7 days).

## Emoji Data

`Resources/emoji.json` is generated and committed. Emoji come from [emojibase-data](https://github.com/milesj/emojibase) (MIT). Other Symbols are whole Unicode blocks (arrows, math, currency, shapes…), named by [Unicode CLDR](https://cldr.unicode.org) annotations (Unicode License v3) where CLDR has them and by their Unicode names otherwise; `scripts/build_emoji_data.swift` adds Chinese names and keywords for the Mac key symbols and other common ones. Emoji this Mac can't draw yet are hidden. License texts are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), which `make app` also copies into the app. To regenerate the data after bumping `EMOJIBASE_VERSION`/`EMOJIBASE_SHA1` or `CLDR_VERSION`/`CLDR_SHA1` in the Makefile:

```bash
make data
```
