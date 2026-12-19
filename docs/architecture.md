# 技術架構

- Squire 是四個功能的集合體：語音輸入、Emoji Picker、歷史剪貼簿、Snippet。
- 這一版完成後三個：Emoji Picker 在 M4 從 `~/GitHub/jianminhuang/emoji-picker` 併入，選單上叫 Emoji & Symbols（§8）。語音輸入目前仍是獨立 App：`~/GitHub/purefuncinc/PhemeMurmur`。
- 慣例沿用這兩個專案（emoji-picker 的 `docs/architecture.md` §1 有對照表）。

## 0. 已定案

| 項目 | 決定 |
| --- | --- |
| App 名稱與 Bundle ID | `Squire`，`com.jianminhuang.Squire`，簽章憑證 `SquireDev` |
| 入口 | 不做 Alfred／Raycast 那種主面板；每個功能有自己的全域快速鍵（2026-12-13 使用者決定） |
| 與 Alfred 的關係 | **取代** Alfred 的 Clipboard History 與 Snippets，沿用 ⇧⌘V；使用者自行在 Alfred 關閉這兩個功能 |
| 面板版面 | 剪貼簿與 Snippet **同一個清單一起搜**：空查詢只列剪貼簿紀錄，釘選的（snippet 與剪貼簿）在最上面；打字時兩邊一起搜，snippet 排前面（最多 5 筆）；用篩選器（Tab、⌘P）只看 Snippets、Text、Images… |
| Snippets 專用快速鍵 | 架構支援（`AppDelegate.snippetsHotkey`），預設 nil |
| Placeholder 語法 | Raycast 語法為主，加上 Alfred 的 `{clipboard:N}` 冒號形式 |
| 剪貼簿紀錄存放 | `~/Library/Application Support/Squire/`（目錄 0700、檔案 0600），不放 `~/.config` 以免跟著 dotfiles 同步出去 |
| snippets.json 存放 | `~/.config/squire/snippets.json`，可同步（可以是 symlink，寫入時會跟著 symlink 寫到實體檔） |
| Emoji & Symbols 入口 | 自己的網格面板與熱鍵 ⌃⌘Space（沿用 emoji-picker），不併進 ⇧⌘V 的清單 |
| Emoji 的 Return | 一律貼上，跟 ⇧⌘V 一樣（2026-12-15 移除 primary action 的決定）；不帶 `primary-action`，也拿掉 ⌘↵ 複製。⌘K 裡的 Copy Unicode、Copy All Emoji in 分區是另一種動作，保留 |
| Emoji 貼上後的剪貼簿 | 跟 snippet 一樣當成「打字」：600ms 後還原原本的剪貼簿，不進歷史剪貼簿。emoji-picker 原本會把 emoji 留在剪貼簿 |
| Emoji 資料存放 | 釘選、自訂關鍵字放 `~/.config/squire/emoji-user-data.json`（可同步）；frecency 放 Application Support 的 `emoji-usage.json`，跟 snippet 的 library／usage 同樣拆法，同步時不會每貼一次就變動 |
| 單元測試 | 先不寫（同 emoji-picker 的決定）；驗證方式見 §9 |

## 1. 與兄弟專案的差異

| 項目 | emoji-picker | Squire |
| --- | --- | --- |
| Target | `Core` ＋ App | `SquireKit`（共用）＋ 每個功能一個 Foundation-only Core（`ClipboardCore`、`SnippetCore`）＋ App |
| 熱鍵 | Carbon，一組 | Carbon，可註冊多組（signature `'SQUR'`），每個功能一組 |
| 鍵盤監聽 | 無 | 共用一個 listen-only `KeyEventTap`（Snippet 關鍵字用；之後語音輸入的單一修飾鍵熱鍵也可以掛上來） |
| 資料檔 | 一個 user-data.json | `JSONFileStore<T>`：通用、延遲 300ms 存檔、偵測外部修改重讀、讀不懂的檔案絕不覆寫 |
| 面板 | emoji 網格 | 可重用的 `SearchPanelController`＋`ListSource` 協定（清單＋詳細資訊＋動作）；併入的 emoji 網格保留自己的 controller，共用 `SquirePanel`／`PanelHost` |
| 問題回報 | 狀態列一行 | `ProblemCenter`：依 context 收集，狀態列圖示變橘色三角形，寫入 error.log |

## 2. 目錄結構

```
Package.swift            5 個 target
Makefile                 build / app / run / install / clean / icon / data
THIRD_PARTY_NOTICES.md   emojibase（MIT）、CLDR（Unicode License v3）授權全文，也會複製進 .app
Resources/               Info.plist、AppIcon、emoji.json（make data 產生，已 commit）
scripts/                 ensure_signing_cert.sh、generate_icon.swift、build_emoji_data.swift
docs/research/           raycast-emoji-search.md（emoji-picker 時期對 Raycast 的調查）
Sources/
  SquireKit/             Paths、ConfigSupport（ConfigError、JSONEdit、JSONScanner）、ErrorLog、
                         Frecency、TextNormalizer、RelativeTime、JSONFileStore
  ClipboardCore/         ClipboardItem、ClipboardHistory、ContentClassifier、ClipboardSearch、ClipboardSettings
  SnippetCore/           Snippet（Library）、SnippetUsage、SnippetSearch、Placeholder、KeywordMatcher、
                         SnippetImport、SnippetSettings
  EmojiCore/             EmojiCatalog、SkinTone、EmojiSearch、EmojiSectionBuilder（EmojiFilter）、
                         GridNavigation、EmojiUserData（EmojiUsage、EmojiPickerImport）
  Squire/
    main.swift
    App/                 AppDelegate、AppConfig、Feature（Feature 協定、ProblemCenter、ActionMenuItem、MenuStyle）
    System/              HotkeyManager、KeyShortcut、KeyEventTap、PasteService、LaunchAtLogin
    UI/                  SquirePanel（PanelHost、PanelStyle）、ListModel、ListViews、SearchPanelController
    Features/Clipboard/  ClipboardFeature、ClipboardMonitor、ClipboardImageStore、ClipboardListSource
    Features/Snippets/   SnippetFeature、SnippetExpander、SnippetEditor、SnippetListSource
    Features/Emoji/      EmojiFeature、EmojiPickerController、EmojiCommand、EmojiItem、EmojiRenderSupport
```

## 3. 擴充：併入其他功能

這一版的切分是為了讓另外兩個功能搬進來時不用改動現有功能。Emoji Picker 已照這個做法併入（M4，見 §8），語音輸入照同樣步驟：

1. **Core**：新增 `VoiceCore`／`EmojiCore` target（Foundation-only，依賴 `SquireKit`），直接搬原專案的 Core。設定檔解析、ErrorLog、Frecency、TextNormalizer 改用 `SquireKit` 的版本。
2. **Feature**：在 `Features/<名稱>/` 實作 `Feature` 協定（選單標題、圖示、子選單、摘要、`accessibilityGranted()`、`willTerminate()`），加進 `AppDelegate.features`。功能之間只透過 AppDelegate 接的 closure 溝通（例如 Clipboard 的 Save as Snippet 開 snippet 編輯器），彼此不認識對方的型別。
3. **快速鍵**：在 `AppDelegate.registerHotkeys` 加一組。Emoji Picker 的 ⌃⌘Space（Carbon）就是這樣加的；PhemeMurmur 的單一修飾鍵熱鍵用 `KeyEventTap` 的 `.flagsChanged` 事件實作，不必再開第二個 event tap。
4. **設定**：`AppConfig` 加一個區段（例如 `"voice": {...}`），沿用嚴格解析與 `JSONEdit` 寫回。Emoji 拿掉 `primary-action` 後沒有設定，所以沒有 `emoji` 區段。
5. **面板**：
   - 清單型功能可以實作 `ListSource`，直接用 `SearchPanelController`。
   - Emoji 是網格，保留自己的 controller（`EmojiPickerController`），只共用 `SquirePanel`／`PanelHost`（不搶焦點的浮動面板、IME 相容的鍵盤處理）。
6. **資料遷移**：
   - emoji-picker 的 `~/.config/emoji-picker/user-data.json` 在首次啟動時匯入（§8）。
   - PhemeMurmur 的 config 也一樣。
   - 搬移時保留原檔不刪。

## 4. 資料檔

| 檔案 | 內容 | 權限 |
| --- | --- | --- |
| `~/.config/squire/config.json` | `clipboard.retention-days`（1–3650，預設 30）、`clipboard.ignored-apps`、`snippets.auto-expand`（預設 true） | 一般 |
| `~/.config/squire/snippets.json` | `{version: 1, snippets: [{id, name, keyword, text, pinned, created, modified}]}`；手改時只有 name、text 必填，缺 id 會自動補 | 一般 |
| `~/.config/squire/error.log` | 保留 7 天 | 一般 |
| `~/Library/Application Support/Squire/clipboard-history.json` | `{version: 1, items: [{id, type, text/image/files, pinned, first-copied, last-copied, copy-count, source-app}]}` | 0600 |
| `~/Library/Application Support/Squire/clipboard-images/<sha256>.png` | 圖片；同內容同檔名，自然去重 | 0600 |
| `~/Library/Application Support/Squire/snippet-usage.json` | 每個 snippet 的 frecency、use-count、last-used | 0600 |
| `~/.config/squire/emoji-user-data.json` | `{pinned: [...], custom-keywords: {emoji: [...]}}`，key 都是不含膚色的原 emoji | 一般 |
| `~/Library/Application Support/Squire/emoji-usage.json` | `{frecency: {emoji: 日期}}` | 0600 |
| `Resources/emoji.json` → `Contents/Resources/` | 1,923 個 emoji 加 1,326 個 Other Symbols，703 KB，一行一筆；`make data` 產生（§8） | 唯讀 |

## 5. 剪貼簿紀錄規則

- 每 0.5 秒檢查 `NSPasteboard.changeCount`。
- **不記錄**：
  - 帶 `org.nspasteboard.ConcealedType`、`TransientType`、`AutoGeneratedType` 的內容（密碼管理器、Squire 自己貼 snippet 時的暫存）。
  - 從 `ignored-apps` 複製的內容；以前景 App 判斷，預設排除鑰匙圈、密碼、1Password、Bitwarden。
  - 超過 1 MB 的文字、超過 30 MB 的圖片。
  - 「暫停記錄」期間的複製。
- **讀取順序**：
  - 先讀檔案，再讀文字，最後讀 PNG／TIFF。
  - 文字只是連結時圖片優先：瀏覽器複製圖片時會同時放 URL。
  - 只保留純文字，不保留 RTF／HTML 格式。
- **去重**：內容相同就移到最上面，次數 +1，來源 App 更新為最新的。Squire 自己的複製（marker type `com.jianminhuang.squire.own`）保留原來源。
- **上限**：未釘選最多 5,000 筆，超過保留天數的會刪掉，連同沒有其他項目用到的圖片檔。啟動時與每小時各清一次。釘選的永久保留。
- **類型**：`text`、`link`（http/https/ftp 含 host、mailto、file）、`color`（`#RGB`、`#RGBA`、`#RRGGBB`、`#RRGGBBAA`）、`image`、`file`。前三種都是文字，類型由內容推得，不存檔。
- **搜尋**：查詢用空白切詞，每個詞都要出現。不分大小寫、全半形、重音。每筆只索引前 100k 字元。

## 6. Snippet

### 搜尋排序

1. 分數：
   - keyword 完全相同 100，name 完全相同 95，name 開頭 80，name 某個字開頭 70。
   - keyword 開頭 65，name 包含 50，keyword 包含 40，內文包含 20。
2. 同分時：釘選優先，再看 frecency，最後依名稱。

### Placeholder（`PlaceholderRenderer`）

- `{clipboard}`、`{clipboard offset=N}`／`{clipboard:N}`：
  - offset 0 是現在剪貼簿上的文字；N 是往前第 N 筆文字紀錄。
  - 現在剪貼簿上的內容沒被記錄時（例如暫停中），會自動校正位移。
- `{date}`、`{time}`、`{datetime}`、`{day}`：
  - `format="..."`（DateFormatter 格式）、`style="short|medium|long|full"`。
  - `offset="+3d"`：單位 y M w d h m s；符號會延續到後面，`-1d 2h` 是往前 1 天 2 小時。
- `{uuid}`。
- `{cursor}`：只認第一個；貼上後送出對應數量的 ← 把游標移回去。
- `{snippet name="..."}`：最多巢狀 5 層，會偵測循環引用。
- 修飾詞：`| uppercase`、`lowercase`、`trim`、`percent-encode`、`json-stringify`。
- 格式不對或不認識的 placeholder 原樣保留，不會吃掉文字。

### 關鍵字展開（`SnippetExpander` ＋ `KeywordMatcher`）

- **監聽**：共用的 listen-only CGEventTap（需要輔助使用權限），保留最後 49 個打出的字元。
- **清空緩衝**的時機：
  - 滑鼠點擊。
  - 方向鍵、Return、Tab、Esc、功能鍵。
  - ⌘／⌃ 組合鍵。
  - 切換 App、切換輸入法。
- **只在 ASCII 輸入法（ABC）時比對**：
  - 注音／拼音組字時，按鍵進的是組字區，不是文件，所以不比對。
  - 已實測：`com.apple.inputmethod.TCIM.Zhuyin` 的 `IsASCIICapable` 是 false，ABC 是 true。
  - 用 Caps Lock 切到 ABC 就能用。
- **比對規則**：
  - 最長的關鍵字優先。
  - 以字母或數字開頭的關鍵字，前一個字元不能是字母或數字。所以 `addr` 不會在 `myaddr` 裡觸發；`;addr` 這種符號開頭的不受限。
- **展開步驟**：送出 N 個 Backspace，貼上展開後的文字，600ms 後還原原本的剪貼簿（期間剪貼簿若被別的程式改了就不還原），最後處理 `{cursor}`。
- **不展開的情況**：
  - Squire 的視窗（snippet 編輯器、面板）正在接收鍵盤輸入時，避免在 Keyword 欄位打字時觸發。判斷用視窗的 `isKeyWindow`，不用 `NSApp.isActive`：選單列 App 的視窗可以在 Squire 不是前景 App 時拿到鍵盤（面板本來就不啟用 App；macOS 14 之後從選單列啟用也不保證成功）。這是預防性的寫法：2026-12-14 手動驗證時 Keyword 欄位被展開，後來查出是 Alfred 的 Snippets 還開著，展開的是 Alfred，`isActive` 失準並沒有實際重現過。
  - 系統開啟 Secure Input 時（密碼欄位），event tap 本來就收不到按鍵。

### 匯入／匯出

- **Import from File…**：Raycast 匯出的 `[{name, text, keyword}]`，或 Squire 自己的 snippets.json。
- **匯入規則**：名稱與內文都相同的略過；keyword 不合法或已被占用的，匯入但拿掉 keyword。完成後顯示摘要。
- **Export to File…**：輸出 Raycast 格式，Raycast 與 Squire 都能匯入。

## 7. 面板（`SearchPanelController`）

- **尺寸**：780×480，左側清單寬 310，右側詳細資訊：預覽在上，metadata 在下。
- **篩選器**：
  - 順序：All →（各 source 的篩選）Snippets → Text → Images → Files → Links → Colors → Pinned。
  - Tab 一下到 Snippets，⇧Tab 一下到 Pinned。
- **快速鍵**：
  - 貼上：Return 貼到原本的 App；⌘1–9 貼上第 N 筆。
  - 面板：⌘K 動作選單，⌘P 篩選選單，Esc 先清除查詢再關閉。
  - ⌘K 選單：方向鍵或滑鼠選項目，Return 執行選到的那項；什麼都沒選時 Return 貼上。macOS 26 用實體按鍵按 Return 時，選單會把反白跳到 Paste 並執行 Paste，不管選到哪項（2026-12-20 追蹤紀錄確認，ABC、注音都一樣；不是 Paste 的 ↵ key equivalent 造成的，換成只顯示 ↩ 字形照樣跳）。`ActionMenuTracker`（選單的 delegate）記住 Return 之前選到的項目，選單送來的動作不是它時改執行它。Emoji 的 ⌘K 選單也用它。
  - 項目動作：⇧⌘P 釘選，⌃X 刪除，⌃⇧X 刪除所有未釘選（要按兩次），⌘O 開啟，⌘S 存成 Snippet，⌘E／⌘D 編輯／複製 Snippet，⌘N 新增 Snippet。
- **破壞性動作**要在 3 秒內按第二次確認，底部會出現橘色提示。
- **沒有輔助使用權限時**，按 Return 不會貼上，只跳出授權提示；之後每秒檢查一次，授權後自動啟用貼上與關鍵字展開，不必重開。

## 8. Emoji & Symbols

從 emoji-picker 併入（2026-12-15）。搜尋、資料、面板的行為照舊，emoji-picker 的 `docs/architecture.md` §3–§5 與 `docs/research/raycast-emoji-search.md` 有完整的來龍去脈；這裡記下現在的樣子與併入時改了什麼。

### 資料（`Resources/emoji.json`）

- **來源**：`emojibase-data@18.0.0`（每一筆都有繁中名稱）與 `cldr-annotations-full@49.0.0`，版本與 shasum 寫在 Makefile；`make data` 下載、驗證後執行 `scripts/build_emoji_data.swift`。結果 commit 進 repo，一般建置不需要網路。
- **分類**：emojibase 的 group 0、1 合併成 Smileys & People；排除元件與區域指示字母。順序照 Apple 和 Raycast（activity 在 travel 前面），最後是 Other Symbols。
- **膚色**：直接用 emojibase 的 5 個單一膚色變體，不自己拼序列。顯示與輸出用 `SkinTone.defaultTone`（原始碼常數，預設無膚色）；釘選、關鍵字、frecency 一律用原 emoji 當 key，貼過或釘過的膚色變體也查得回原 emoji。
- **Other Symbols**：箭頭、數學、技術符號（⌘ ⌥ ⌃ ⎋）、貨幣、類字母、數字形式、圍繞字母數字、幾何圖形、雜項符號、裝飾符號 11 個區塊，加上 CLDR 有命名的其他非 ASCII 字元（`± ° • …`）；排除已是 emoji 的字元與 APL、括號零件等。名稱優先用 CLDR，否則用小寫的 Unicode 名稱；腳本的 `symbolExtras`、`chineseForWord` 補中文名稱與關鍵字（arrow → 箭頭）。
- **等價字元**：Swift 字串比較用 canonical equivalence（U+2329 與 U+3008 是同一個字串），`EmojiCatalog` 會判定重複，所以腳本會避開。
- **畫不出來的字**：`EmojiRenderSupport` 啟動時隱藏 Apple Color Emoji 畫不出來的 emoji，以及所有字型都沒有的符號。macOS 26.5 上隱藏 15 筆（9 個 Emoji 18 字元、6 個符號），選單的數量提示會寫。
- **打包**：Makefile 把 emoji.json 和 THIRD_PARTY_NOTICES.md 複製進 `Contents/Resources/`，App 用 `Bundle.main` 讀。不使用 SwiftPM 的 `resources:`／`Bundle.module`：手工組的 `.app` 會因此簽章失敗（unsealed contents）。

### 搜尋（`EmojiSearch`）

查詢正規化（`TextNormalizer`），依空白切詞並去掉詞兩側的 `:`，每個詞都要命中，總分是各詞分數相加。

| 命中方式 | 分數 |
|---|---|
| 整個名稱相同（en 或 zh） | 100 |
| 自訂關鍵字相同／前綴 | 95／85 |
| 名稱中的完整詞（`heart` ⊂ `red heart`） | 80 |
| shortcode 相同（查詢以 `:` 開頭時直接算 100） | 78 |
| 名稱或名稱中某個詞的前綴 | 75 |
| shortcode 前綴 | 70 |
| tag 相同；中文詞出現在中文名稱中間（`箭頭` ⊂ `向上箭頭`） | 65 |
| tag 前綴 | 55 |
| 名稱包含 | 45 |
| tag 或自訂關鍵字包含 | 35 |
| 分類名稱前綴（沒有其他命中時才算） | 20 |
| 多詞查詢剛好等於名稱／是名稱前綴（`thumbs up`） | +100／+50 |

排序：
1. 強命中（每個詞至少 65 分）在前。
2. 同一強弱等級內，emoji 在 Other Symbols 前面；使用者釘選過、用過或加過關鍵字的符號不受這條限制。符號多半用 Unicode 原名（`right tack`、`smile`），不這樣會把 emoji 擠下去。
3. 分數高的在前；同分時依序比釘選順序、frecency、英文名稱較短者、原始順序。

### 面板（`EmojiPickerController`）

- 720×480，8 欄網格。空查詢：Pinned（使用者排的順序）→ Frequently Used（最多兩列 16 個）→ 各分類；有查詢時只有一個 Results。分類選單另有 Pinned、Frequently Used。
- 鍵盤處理同 ⇧⌘V 面板：搜尋框一直保有焦點，方向鍵、Return、Tab、Esc 從 `doCommandBy` 進來，注音組字中不搜尋；⌘ 快速鍵從 `SquirePanel` 進來，注音鍵盤回報非拉丁字元時改比對按鍵位置。
- 快速鍵：Return 貼上；⌘K 動作選單；⌘. 釘選；⌥⌘↑／↓ 移動釘選；⌘E 編輯自訂關鍵字（底部列變輸入框，逗號分隔，Return 存、Esc 取消）；⌥⇧⌘C Copy Unicode（`U+1F44D`）；⌘P 分類選單、Tab／⇧Tab 換分類；Esc 先清除查詢再關閉。Reset Ranking、Copy All Emoji in 分區只在 ⌘K。點一下格子就貼上。
- 每貼一次記一次 frecency（半衰期 7 天）；Copy Unicode、Copy All 不算。
- 沒有輔助使用權限時，Return 不貼上，只跳出授權提示（同 §7）。

### 熱鍵 ⌃⌘Space

Carbon `RegisterEventHotKey` 會在按鍵送到前景 App 之前吞掉它，所以系統的「表情符號與符號」（同一組快速鍵）不會一起跳出，也不需要權限（emoji-picker 2026-12-12 實測）。獨立的 EmojiPicker 還在執行時，Squire 註冊同一組也會成功（2026-12-15 實測回傳 `noErr`），所以不會報衝突；要先結束 EmojiPicker、關掉它的 Launch at Login。

### 從 EmojiPicker 搬過來

- **資料匯入**：`emoji-user-data.json` 與 `emoji-usage.json` 都不存在時（第一次啟動），讀 `~/.config/emoji-picker/user-data.json`，拆成這兩個檔；原檔不動。讀不懂就寫進 error.log，不影響啟動。
- **跟 EmojiPicker 不同的地方**：
  - 沒有 `primary-action`、⌘↵ 複製（§0）。
  - 貼上後還原剪貼簿（§0）。
  - 新增 ⌘P、Tab／⇧Tab 換分類，和 ⇧⌘V 面板一致。
  - 設定與 error.log 在 `~/.config/squire`。
  - 選單列的數量提示在 Emoji & Symbols 子選單。

## 9. 測試（暫緩）與驗證方式

- 使用者決定先不寫測試。之後要加的話，做法和 emoji-picker `docs/architecture.md` §6 相同：Command Line Tools 只有 Swift Testing，需要指定 framework 路徑。
- 本次用兩個暫時的驗證程式（不放進 repo），在 scratchpad 用 symlink 引用 `Sources/`：
  1. **Core 驗證**：
     - 102 項檢查，涵蓋 placeholder、關鍵字比對、snippet library、Alfred／Raycast 匯入匯出、剪貼簿紀錄、搜尋、分類、設定檔錯誤訊息、`JSONEdit`。
     - `JSONFileStore` 也有檢查：存檔後 symlink 仍在、外部修改會重讀、壞檔不覆寫、權限 0600／0700。
     - 結果 101 項通過。唯一失敗的是驗證程式本身的預期值寫錯（空查詢時釘選的 snippet 應該排第一，程式行為正確）。
     - 實際讀到使用者的 Alfred snippets 7 筆。
  2. **面板離屏渲染**：
     - 在假的 HOME（`CFFIXED_USER_HOME`）下建立範例資料，不顯示視窗，把面板畫成 PNG。
     - 檢查各狀態：空查詢、選取、搜尋、CJK 搜尋、每個篩選器、Tab／⇧Tab 循環、placeholder 展開。
     - 因此修正了兩個版面問題：
       - 詳細資訊的預覽區被 metadata 擠成兩行半。
       - 大圖的 intrinsic size 會把面板撐寬，因為 compression resistance 高於視窗的 stay-put priority。
- M4（Emoji & Symbols）用同樣的方式另寫兩個驗證程式（2026-12-15）：
  1. **Core 對照**：
     - 108 項檢查，把新的 `EmojiCore` 和 emoji-picker 原本的 `EmojiPickerCore` 放進同一個程式比對。
     - 涵蓋：catalog 順序；32 個中英文查詢（含 `:joy:`、全形、`箭頭`、`cmd`、空白查詢）與每個分類內的搜尋結果；每個篩選器 × 4 種查詢的分區；釘選、移動、關鍵字切分、frecency；寬鬆解碼；壞掉的舊檔會指出 key。
     - 實際讀使用者的 `~/.config/emoji-picker/user-data.json`：2 個釘選、1 組關鍵字、9 筆 frecency，匯入後與舊程式讀到的完全相同。
     - 全部通過，結果與舊版逐一相同。Release build 每次查詢約 5 ms。
  2. **面板離屏**：
     - 33 項檢查，在假的 HOME 下執行 `EmojiFeature` 與 `EmojiPickerController`，不顯示視窗、不貼上也不複製（context 設成沒有輔助使用權限）。
     - 涵蓋：第一次啟動的匯入；`start()` 約 100 ms（1,914 emoji、1,320 符號，隱藏 15 筆）；底部名稱與提示；`heart`、`台灣`、`:joy:`、`cmd`；沒有權限時 Return 關面板並要求授權、不記使用；⌘.、⌥⌘↑、⌘E（模擬注音鍵盤的 ㄍ）、關鍵字儲存與去重、編輯中 ⌘C 留給輸入框；Esc 兩段；Tab／⇧Tab；檔案寫入位置與 0600／0700 權限；舊檔沒被改；第二次啟動不再匯入。
     - 全部通過，並截圖確認空查詢、搜尋、關鍵字編輯、Other Symbols 四種畫面。
  - ⌘K 選單、⌘P 分類選單會進入選單迴圈，Copy Unicode 會改到真的剪貼簿，這三項沒有自動驗證。⌘K 選單按 Return 跳到 Paste 只有實體按鍵會發生，用 `NSApp.postEvent` 送的按鍵重現不了，只能手動確認（§11）。
- 沒有自動驗證、必須手動確認的項目見 §11。

## 10. 里程碑

1. ✅ **M1 Core**：SquireKit、ClipboardCore、SnippetCore，自動驗證見 §9。
2. ✅ **M2 App**：面板、剪貼簿監聽、圖片、Snippet 編輯器、關鍵字展開、匯入匯出、選單列、設定檔。`swift build`（debug／release）零警告，離屏渲染驗證見 §9。
3. ⏳ **M3 手動驗證**：見 §11，需要實機與輔助使用權限。
4. ⏳ **M4 併入 Emoji Picker**：程式與自動驗證完成（2026-12-15，見 §8、§9），手動驗證見 §11。
5. **M5 併入語音輸入**（PhemeMurmur，做法見 §3）。

## 11. 手動驗證清單

- [x] `make app` 建立 `SquireDev` 憑證並簽章；開啟後授權輔助使用
- [x] Alfred 關閉 Clipboard History 與 Snippets 後，⇧⌘V 開啟 Squire 面板（Alfred 沒關時兩者會搶 ⇧⌘V）
- [x] 在各 App 複製文字、連結、色碼、圖片（截圖 ⌃⇧⌘4）、Finder 檔案，面板依序出現，來源 App 圖示正確
- [x] 從 1Password／密碼 App 複製的密碼不會出現
- [x] Return 貼到原本的 App；⌘1–9
- [x] 注音輸入法下在面板搜尋中文（組字中不搜尋，選字後才搜尋）
- [x] 釘選、刪除、刪除所有未釘選（按兩次）、Save as Snippet
- [x] ⌘K 選單用 ↓ 選到 Delete 後按 Return：執行 Delete，不會貼上
- [x] 關鍵字展開（先準備有 keyword 的 snippet，並在 Alfred Preferences → Features → Snippets 關掉自動展開，否則 Alfred 會自己展開同樣的 keyword，分不出是誰展開的）：
  1. 在其他 App（例如備忘錄）用 ABC 輸入法打某個 keyword，會被換成 snippet 內容。
  2. 切到注音再打同一個 keyword，不會展開。
  3. 開啟 Snippet 編輯視窗（Create Snippet…），在 Keyword 欄位打同一個已存在的 keyword，字會原樣留著，不會被換成 snippet 內容。Squire 的視窗在接收鍵盤輸入時不偵測關鍵字，否則填 keyword 時就會被展開掉。
- [x] `{cursor}` 與剪貼簿還原（先新增 snippet：Name `Markdown Link`、Keyword `;mdl`、內文 `[{cursor}]({clipboard | trim})`）：
  1. 複製一個網址（例如 `https://example.com`），在備忘錄用 ABC 打 `;mdl`：變成 `[](https://example.com)`，游標停在 `[]` 中間，接著打 `Example` 得到 `[Example](https://example.com)`。
  2. 接著按 ⌘V：貼出的是原本的網址，不是 `[](...)`，表示剪貼簿已還原；⇧⌘V 面板最上面仍是那個網址，展開的文字沒有變成新紀錄。
  3. 再新增一個兩行的 snippet：第一行 `您好 {cursor}，`、第二行 `謝謝！`。從 ⇧⌘V 面板貼上，游標停在 `您好` 後面（確認往回移時，換行和中文字各算一個字元）。
- [x] 在 Finder 手改 snippets.json，再開面板就看到變更
- [x] 把 config.json 改壞：按 ⇧⌘V 跳出一次警告，狀態列變橘色；修好後恢復
- [x] 保留天數（不必等一天）：
  1. 先複製一張圖片：CleanShot 截圖到剪貼簿，或在 Safari 圖片上按右鍵「拷貝影像」。按 ⇧⌘V 確認最上面那筆是 `Image (寬×高)`，不是檔名；Finder 複製的圖片檔會記成檔案，不會產生 PNG。再釘選另一筆，然後從選單 Quit 結束 Squire（結束時才會把紀錄寫回檔案）。
  2. 執行 `swift scripts/age_clipboard_history.swift 2`，把所有項目的時間往前移 2 天。Squire 還開著時腳本會拒絕執行。
  3. 重新開啟 Squire，面板上每筆的時間都變成 2d 以上；保留 30 天的設定下都還在。
  4. 選單 Clipboard History → Keep History For → 1 Day：未釘選的立刻消失，釘選的還在，那張圖片的 PNG 也從 `~/Library/Application Support/Squire/clipboard-images/` 移除（Finder 按 ⇧⌘G 貼上路徑即可打開）。
  5. 改回 30 Days。
- [x] Launch at Login

### M4 Emoji & Symbols

- [ ] 結束獨立的 EmojiPicker 並關掉它的 Launch at Login，`make install` 後在各 App 按 ⌃⌘Space：出現 Squire 的 emoji 面板，系統的「表情符號與符號」不會跟著跳出
- [ ] 第一次開面板：Pinned 是 EmojiPicker 時期的 👍 😄，Frequently Used 也在，選到 👍 時底部顯示 `good`；`~/.config/emoji-picker/` 沒被改
- [ ] Return 貼到原本的 App；接著按 ⌘V 貼出的是原本剪貼簿的內容，⇧⌘V 歷史也沒有多出那個 emoji
- [ ] 注音輸入法下搜尋中文：組字中按 Enter 只確定選字，再按一次才貼上；候選字視窗開著時方向鍵只移動候選字
- [ ] ⌘K 選單、⌘P 分類選單能用方向鍵和 Enter 操作；Tab／⇧Tab 換分類
- [x] ⌘K 選單用 ↓ 選到 Pin Emoji 後按 Enter：釘選，不會貼上
- [ ] ⌥⇧⌘C 後 ⌘V 貼出 `U+1F44D`，⇧⌘V 歷史有這一筆
- [ ] ⇧⌘V 面板開著時按 ⌃⌘Space，換成 emoji 面板；反過來也一樣
- [ ] 選單列 Emoji & Symbols 子選單顯示「Emoji: 1914, Symbols: 1320」，滑鼠移上去顯示資料來源與隱藏數量
