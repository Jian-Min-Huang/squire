<p align="center"><img src="docs/icon.png" width="128" alt="Squire app icon"></p>

<h1 align="center">Squire</h1>

一個 macOS 選單列 app，收錄我實際會用到的 Alfred／Raycast 功能：**Clipboard History**、**Snippets**、**Emoji & Symbols** 和 **Voice Input**。

純 AppKit、零相依套件、macOS 26。

## 建置需求

- macOS 26
- Xcode Command Line Tools（Swift 6.2）

## 首次執行

1. `make clean && make install`：建置 Squire、複製到 `/Applications` 並打開。
2. 系統詢問時，授予 **Accessibility** 權限（System Settings → Privacy & Security → Accessibility；中文介面是「系統設定 → 隱私權與安全性 → 輔助使用」）。Squire 需要它才能貼到其他 app、展開 snippet 關鍵字、偵測語音輸入鍵。沒有這個權限時，Squire 仍會記錄剪貼簿，只是按 Return 會改成請求權限，而不是貼上。
3. 第一次按 Right Shift 時，macOS 會請求 **Microphone**（麥克風）權限。允許後再按一次 Right Shift。

## ⇧⌘V 面板

- 搜尋欄空白時：**Pinned**（snippet 和剪貼簿項目）在最上面，接著是 **Clipboard History**，最新的在前。
- 打字時兩邊一起搜：最符合的 snippet（最多 3 筆）排前面，接著是符合的剪貼簿項目。
- 篩選器依 Tab 的順序：All → Snippets → Text → Images → Files → Links → Colors → Pinned。

任何項目都能用的按鍵：

| 按鍵 | 動作 |
| ---- | ------ |
| Return | 貼到原本所在的 app |
| ⌘1 … ⌘9 | 貼上第 1 … 9 個項目 |
| ⌘K | 所選項目的所有動作 |
| ⇧⌘P | 釘選／取消釘選 |
| ⌃X | 刪除（snippet 要再按一次確認） |
| Tab／⇧Tab、⌘P | 下一個／上一個篩選器、篩選器選單 |
| Esc | 先清除搜尋，再關閉 |

只限剪貼簿項目或 snippet 的按鍵：

| 按鍵 | 動作 |
| ---- | ------ |
| ⌘O | 剪貼簿項目：用瀏覽器打開連結、用 Preview 打開圖片、在 Finder 顯示檔案 |
| ⌘S | 剪貼簿文字：存成 snippet |
| ⌘E／⌘D | Snippet：編輯／複製一份 |
| ⌘N | 新增 snippet |

## Clipboard History

- 保留文字、圖片和檔案，以及它們來自哪個 app。再次複製同樣的內容會把它移到最上面。
- 預設保留 30 天（選單：**Clipboard History → Keep History For**）。釘選的項目永久保留。
- 不記錄密碼：密碼和其他被 app 標記為 concealed 或 transient 的內容，以及從 `ignored-apps` 裡的 app 複製的任何內容（預設為 Keychain Access、Passwords、1Password 和 Bitwarden），都不會記錄。
- 大小限制：超過 1 MB 的文字、超過 30 MB 的圖片不會記錄。
- 選單的 **Pause Recording** 會停止記錄，直到你重新打開它或 Squire 重新啟動。
- 歷史紀錄存放在 `~/Library/Application Support/Squire/`（只有你能讀取），不在會同步的設定資料夾裡。

## Snippets WIP 🚧

從選單（**Snippets → Create Snippet…**）、面板裡的 ⌘N，或對剪貼簿項目按 ⌘S 建立。一個 snippet 有名稱、可省略的 **keyword**（關鍵字），以及可以含 placeholder 的文字。

在任何 app 打出關鍵字，它就會被替換成 snippet。關鍵字只在選用 ASCII 輸入法（ABC）時有效；使用注音或拼音時，要先切換到 ABC（例如用 Caps Lock）。用 **Snippets → Expand Keywords as You Type** 可以關閉展開。

Placeholder 使用 Raycast 的語法（編輯器的 **Insert Placeholder** 選單會列出全部）：

| Placeholder | 會變成 |
| --- | --- |
| `{clipboard}` | 目前的剪貼簿文字；`{clipboard offset=1}`（或 Alfred 的 `{clipboard:1}`）是前一筆 |
| `{cursor}` | 貼上後游標停留的位置 |
| `{date}` `{time}` `{datetime}` `{day}` | 現在的時間；選項 `format="yyyy-MM-dd"`、`style="short\|medium\|long\|full"`、`offset="+3d"`（單位 `y M w d h m s`，例如 `-1w 2d`） |
| `{uuid}` | 一個新的 UUID |
| `{snippet name="Other"}` | 另一個 snippet 的文字 |

任何 placeholder 都能加上修飾詞：`{clipboard | uppercase}`、`lowercase`、`trim`、`percent-encode`、`json-stringify`。不是有效 placeholder 的內容會照原樣保留。

Snippet 存放在 `~/.config/squire/snippets.json`，所以這個檔案可以同步（用 symlink 指到 Dropbox 也行）。磁碟上對它的修改，Squire 會讀進來。**Import from File…** 讀取 Raycast 的匯出格式（以及 Squire 自己的檔案），**Export to File…** 寫出 Raycast 的格式。

## Emoji & Symbols

在任何 app 按 **⌃⌘Space**，用英文或繁體中文輸入（`heart`、`讚`、`:joy:`、`cmd` → ⌘、`箭頭` → →），用方向鍵移動，按 **Return** 貼上。除了 emoji，還有約 1,300 個 **Other Symbols**：箭頭、數學、貨幣、形狀和 Mac 按鍵符號，與 emoji 同樣符合時排在 emoji 後面。macOS 內建的 Emoji & Symbols 檢視器也用這個快速鍵，Squire 執行時它不會打開。

搜尋欄空白時，網格最上面是 **Pinned** 和 **Frequently Used**（使用頻率每 7 天減半），接著是各個分類。

| 按鍵 | 動作 |
| --- | --- |
| Return | 貼到原本所在的 app |
| ⌘K | 所選 emoji 的所有動作（還有 Reset Ranking、分區的 Copy All Emoji） |
| ⌘. | 釘選／取消釘選 |
| ⌥⌘↑／⌥⌘↓ | 把釘選往上／往下移 |
| ⌘E | 編輯自訂關鍵字（以逗號分隔；Return 儲存，Esc 取消），例如 `lgtm` → 👍 |
| ⌥⇧⌘C | 複製 Unicode 碼位（`U+1F44D`） |
| Tab／⇧Tab、⌘P | 下一個／上一個分類、分類選單 |
| Esc | 先清除搜尋，再關閉 |

跟 snippet 一樣，貼上 emoji 是「打字」而不是複製：剪貼簿會還原成原本的內容，歷史剪貼簿也不會記錄。Copy Unicode 則是真的複製。

釘選和自訂關鍵字存放在 `~/.config/squire/emoji-user-data.json`，可以同步；排名存放在 `~/Library/Application Support/Squire/emoji-usage.json`。膚色：修改 `Sources/EmojiCore/SkinTone.swift` 裡的 `SkinTone.defaultTone` 後重新建置。

## Voice Input

在任何 app 按 **Right Shift**，說話，再按一次：錄音會轉成文字，貼到你正在輸入的地方。**Esc** 取消錄音。錄音時選單列圖示會變成紅色錄音鍵，轉錄時變成藍色對話框。

- **Provider**（選單：**Voice Input → Provider**）：`Apple` 是 macOS 的裝置端語音辨識，免費、可離線（第一次使用某個語言時會下載它的模型）。其他 provider 都是 OpenAI 帳號：選了沒有 key 的 provider 會詢問 key，key 存在登入鑰匙圈（service `com.jianminhuang.Squire`），絕不寫進 config.json。要用多組 key，就每組 key 加一個項目。
- **Prompt**：範本決定說話的語言，也可以加上 `prompt`，用 LLM 改寫轉錄文字（僅限 OpenAI）：`zh_TW-en_US` 翻譯成英文，`zh_TW-Cleanup` 去掉贅字並處理口語中的自我更正。provider 是 Apple 時，有 prompt 的範本會變灰。
- **Voice Commands**：口語格式指令，每個可以個別打開：換一行（new line）、空一行（blank line）、分隔線（divider）、第一點…第十點（numbered points）。它們在 prompt 之前套用，所以翻譯後仍保留口述的結構。
- **Hotkey**：Right Shift、Right Option、Right Control、Right Command 或 Fn／Globe。這個鍵仍會傳到你所在的 app，所以挑一個打字時用不到的。

轉錄的文字會留在剪貼簿和歷史剪貼簿，貼錯地方時可以從 ⇧⌘V 再貼一次。短於半秒的錄音會被捨棄。

## 設定

`~/.config/squire/config.json`，第一次啟動時建立。選單也會修改它。不認識的 key 和錯誤的值會連同 key 路徑一起回報，在檔案修好之前，Squire 會沿用上一份能用的設定。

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

| Key | 值 |
| --- | --- |
| `clipboard.retention-days` | 1–3650 |
| `clipboard.ignored-apps` | 複製內容永遠不記錄的 app 的 Bundle ID |
| `snippets.auto-expand` | 打字時展開關鍵字 |
| `voice.providers` | provider 名稱 → `{}`；**Provider** 選單列的就是這些。`"Apple"` 是裝置端辨識；其他名稱都是 OpenAI 帳號，key 以該名稱存在鑰匙圈。`"active": true` 標記正在使用的那個（沒有標記時用名稱排序的第一個） |
| `voice.prompt-templates` | 範本名稱 → `{ "language": "zh", "prompt": "…" }`；`language` 是 ISO-639-1（省略就自動偵測），`prompt` 用 OpenAI 做後處理。`"active": true` 標記正在使用的那個（沒有標記時用 `zh_TW`） |
| `voice.hotkey` | `right-shift`、`right-option`、`right-control`、`right-command` 或 `fn` |
| `voice.prefix` | 加在每段轉錄文字前面的文字 |
| `voice.voice-commands` | `new-line`、`blank-line`、`divider`、`numbered-points` 中哪些要打開 |

Emoji & Symbols 在設定檔裡沒有設定。有 `prompt` 的 active 範本需要 OpenAI provider；搭配 Apple 時，Squire 會像其他錯誤一樣回報。除了 `voice.hotkey`，快速鍵都是 `Sources/Squire/App/AppDelegate.swift` 裡的常數：`clipboardHotkey`（⇧⌘V）、`snippetsHotkey`（沒有；設定一個就能直接用 Snippets 篩選器打開面板）和 `emojiHotkey`（⌃⌘Space）。錯誤會記錄到 `~/.config/squire/error.log`（保留 7 天）。

## Emoji 資料

`Resources/emoji.json` 是產生出來並提交進 repo 的。Emoji 來自 [emojibase-data](https://github.com/milesj/emojibase)（MIT）。Other Symbols 是整個 Unicode 區塊（箭頭、數學、貨幣、形狀…），CLDR 有收錄的用 [Unicode CLDR](https://cldr.unicode.org) annotations 的名稱（Unicode License v3），沒有的用 Unicode 名稱；`scripts/build_emoji_data.swift` 為 Mac 按鍵符號和其他常用符號加上中文名稱與關鍵字。這台 Mac 還畫不出來的 emoji 會隱藏。授權條款全文在 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，`make app` 也會把它複製進 app。在 Makefile 改了 `EMOJIBASE_VERSION`／`EMOJIBASE_SHA1` 或 `CLDR_VERSION`／`CLDR_SHA1` 之後，重新產生資料：

```bash
make data
```
