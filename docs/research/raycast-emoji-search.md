# Raycast「Search Emoji & Symbols」復刻調研

- 調研日期：2026-12-11
- 參考對象：Raycast macOS 2.16.1（本機安裝版本）＋官方手冊、changelog
- 本機環境：macOS 26.5.1、Apple Silicon、Swift 6.2.3（只有 Command Line Tools，**未安裝 Xcode**）、Node 24、SDK 26.2（含 `FoundationModels.framework`）

> 第 3 節來自本機 Raycast 前端 bundle（minified JS）的行為觀察，用來推導規格。實作時寫自己的程式碼，不搬用 Raycast 的程式碼、圖示或素材。

---

## 1. 結論摘要

1. **功能核心**是一個浮動的 emoji 網格面板。它能用名稱、分類和自訂關鍵字搜尋，Enter 直接貼到目前的 App。另外有釘選（Pin）、常用（frecency）、預設膚色、自訂關鍵字，查不到結果時改用 AI 依語意推薦，也能搜尋非 emoji 的 Unicode 符號。
2. **建議技術路線**：原生 Swift。AppKit `NSPanel` 負責外框，裡面用 SwiftUI 畫網格，以 SwiftPM 建置，不需要 Xcode。
3. **建議資料來源**：`emojibase-data@18.0.0`（MIT 授權，涵蓋 Emoji 18，有英文和繁中的名稱與關鍵字）。非 emoji 符號用 Unicode 字元名稱，再補上 CLDR annotations。
4. **搜尋**：總共約 4k 筆資料，放在記憶體裡線性掃描就夠了，不需要 FTS。排序依序是分級匹配分數、釘選，最後是 frecency。
5. **AI fallback**：可以用 Apple 的 Foundation Models（裝置端模型，免費，不上傳資料）。條件是 macOS 26、Apple Silicon，並且開啟 Apple Intelligence。
6. **主要風險**：
   - 貼上到其他 App 需要「輔助使用」權限。
   - 沒有 Xcode 時，ad-hoc 簽章每次重新建置都會讓權限失效，要改用固定的自簽憑證。
   - 用 Globe 鍵當熱鍵需要 CGEventTap，使用者也得調整系統設定。
   - Raycast 的 inline `:` 只在它自己的輸入框裡有效。要做到全系統都能用，難度高很多，建議放在範圍外。

---

## 2. Raycast 功能規格（官方文件）

### 2.1 搜尋
- 比對**名稱、分類、自訂關鍵字**。Unicode 名稱和自訂關鍵字的效果一樣。
- Navigation Bar 有分類篩選：Smileys & People、Symbols、Flags 等。
- 符號（箭頭、度數、勾勾等）也能用名稱搜到。
- **AI Results**：沒有直接匹配時自動出現，有結果時按 `Tab` 也能叫出來。例如搜「nailed it」會得到 💯 🎯。支援非英文的查詢。這個功能在 1.65.0（2024-01）推出，當時需要 Pro。

### 2.2 動作與快捷鍵（macOS）

| 動作 | 快捷鍵 |
|---|---|
| 貼上到目前 App（預設主動作） | `↵` |
| Copy to Clipboard | `⌘ ↵` |
| Paste and Keep Window Open | `⇧ ⌘ ↵` |
| Paste with Skin Tone…（只出現在支援膚色的 emoji） | `⌥ ⌘ V` |
| Copy with Skin Tone… | `⌥ ⌘ C` |
| Copy Unicode（輸出 `U+1F600` 格式） | `⌥ ⇧ ⌘ C` |
| Pin / Unpin | `⌘ .` |
| Edit Custom Keywords | `⌘ E` |
| 顯示 AI 建議 | `Tab` |
| 調整欄數／重設欄數 | `⌘ -`、`⌘ +`／`⌘ 0` |

「with Skin Tone…」會開一個子選單，預覽六種膚色。選了只作用在這一次，不會改掉預設膚色。

### 2.3 設定
- **Column Count**：6–10 欄
- **Primary Action**：決定 `↵` 執行哪個動作（貼上或複製等）
- **Emoji Skin Tone**：預設膚色
- **Save AI-generated custom keywords**：開啟後，用 AI 結果貼上或複製時，會把當次查詢字串存成該 emoji 的自訂關鍵字，下次不用 AI 也搜得到
- **Disable Inline Emoji Picker**
- 指令可綁全域熱鍵

### 2.4 取代系統 emoji 面板
把系統設定 → 鍵盤 →「按下 🌐 鍵時」改成「不執行任何動作」，再把 Raycast 指令的熱鍵設成 `globe`。

### 2.5 Inline `:` 選單（2.1 版新增，2026-09）
在 Raycast 自己的輸入框（Notes、AI Chat、Snippet 編輯器等）打 `:` 會跳出建議。排序依序是釘選、frecency、名稱匹配。**不會打字進第三方 App**。

---

## 3. 從 Raycast 2.16.1 前端觀察到的實作細節

搜尋本身在原生後端執行，前端透過 IPC 呼叫 `/extension/emoji-picker/search`。資料存在 `~/Library/Application Support/com.raycast.macos/emoji.db`，是加密的 SQLite，所以排序演算法本體看不到。以下是前端看得到的部分。

### 3.1 資料模型
```ts
record = {
  id: number,
  symbol: string,             // 例如 "👍"
  name: string,
  category: "smileys_people" | "animals_nature" | "food_drink" | "activity"
          | "travel_places" | "objects" | "symbols" | "flags"
          | "unicode_symbols"     // UI 顯示為 "Other Symbols"
          | "ai_suggestion",
  supportsSkinTones: boolean,
  customKeywords: string[],
  pinned?: number,            // 釘選順序（可上下移動）
  frecencyDate?: number,      // 用來排「Frequently Used」
}
```
後端 IPC：`get`、`pin`、`unpin`、`movePinnedUp`、`movePinnedDown`、`uprank`（用過一次就呼叫）、`resetRanking`、`updateCustomKeywords`。

### 3.2 版面（分區）規則
- **查詢為空**時依序顯示：
  1. **Pinned**：依 `pinned` 升冪排列
  2. **Frequently Used**：取 `frecencyDate` 由大到小的前 **欄數 × 2** 個，也就是兩整列
  3. 各分類，順序固定：smileys_people → animals_nature → food_drink → activity → travel_places → objects → symbols → flags → unicode_symbols
- **有查詢**時：
  - **Results**：標題旁顯示數量，結果被截斷時顯示 `N+`，可見有上限（`hasMore`）
  - **AI Results**：載入中先顯示佔位格
- 分類下拉選單的選項：Pinned、Frequently Used、各分類、AI Results。

### 3.3 額外動作（文件沒寫）
Copy All Emojis from Section、Save as Snippet、Delete Custom Keywords、Reset Ranking（取消 frecency 加權）、Move Pin Up/Down。

### 3.4 膚色套用演算法
1. `supportsSkinTones` 為 false 時，原樣輸出。
2. 依 ZWJ（`U+200D`）切開序列。🤝 類的握手組合序列要另外處理，改用 `ZWJ 🤝 ZWJ` 當分隔符。
3. 每一段先移除原有的 `\p{Emoji_Modifier}`。如果該段是 `\p{Emoji_Modifier_Base}`，就在第一個 `\p{Extended_Pictographic}` 後面插入膚色修飾字元（`U+1F3FB`–`U+1F3FF`）。
4. 最後用原本的分隔符接回去。

膚色選項：none / light / mediumLight / medium / mediumDark / dark。

### 3.5 AI 建議流程
1. 先正規化查詢字串（trim，把連續空白合成一個）。
2. **debounce 200ms**，新查詢送出時用 AbortController 取消舊請求。
3. 呼叫伺服器端的 AI 任務 `emoji-suggest`。輸入是 `{query}`，輸出是**串流的純文字**。
4. 前端用 `Intl.Segmenter` 切成字素（grapheme），濾掉字母、數字、空白和逗號，再去重。
5. AI 結果要釘選或加關鍵字時，用 `get({symbol, ignoringSkinTones: true})` 對回資料庫裡的真實記錄。

### 3.6 Inline popover
- **compact 模式**：顯示 6 個常用 emoji，數量不夠時用預設清單補滿，最後放一格「Open Emoji Picker」。
- **expanded 模式**：依分區顯示。
- **search 模式**：顯示結果。
- `Enter` 和 `Tab` 都是選取。

---

## 4. 資料來源比較

| 來源 | 版本／更新 | 授權 | 內容 | 評估 |
|---|---|---|---|---|
| **emojibase-data** | 18.0.0（2026-10） | MIT | 30+ 語系，**含 `zh-hant`**。提供 label、tags、group/subgroup、skins、version，以及 CLDR、GitHub、iamcal 等 shortcodes | ✅ **首選** |
| cldr-annotations-full | 49.0.0（2026-10） | Unicode License | CLDR 原始名稱與關鍵字，也收錄部分非 emoji 符號（箭頭、數學、貨幣等） | 補符號的多語名稱 |
| unicode-emoji-json | 0.9.0（2026-04） | MIT | 英文資料，較精簡 | 備選 |
| @emoji-mart/data | 1.2.1（2024-04） | MIT | 已經停止更新 | ❌ |
| Apple CoreEmoji（私有框架資源） | 隨 OS 更新 | Apple 私有 | `zh_TW.lproj/AppleName.strings` 有 1,919 筆繁中名稱，另有搜尋索引 plist | ❌ 私有 API、不可散布，只適合參考 |

**實測 emojibase-data 18.0.0（en、zh-hant 筆數相同）**：
- 基礎 emoji 1,958 個。其中 332 個支援膚色，膚色變體共 2,040 個。最大版本為 Emoji 18。
- 範例：
  - 😂 en 名稱 `face with tears of joy`，tags 有 lol、haha、rofl…；zh-hant 名稱「感動」，tags 有 哈哈、喜極而泣、哭笑不得…
  - 👍 zh-hant 名稱「讚」，tags 有 好棒、我喜歡、正點…
- 群組名稱有繁中：笑臉和情緒、人物和身體、元件、動物和自然…。**「元件」（Component，group 2）要排除。**

**非 emoji 符號（Raycast 的 Other Symbols）**：emojibase 沒有收錄。可以挑選以下區塊，名稱用 Swift `Unicode.Scalar.Properties.name` 或 `UnicodeData.txt`，再用 CLDR annotations 補中文名稱與關鍵字：
- Arrows `2190–21FF`
- Mathematical Operators `2200–22FF`
- Misc Technical `2300–23FF`（含 ⌘ ⌥ ⇧ ⌫）
- Letterlike `2100–214F`
- Currency `20A0–20CF`
- Geometric Shapes `25A0–25FF`
- Misc Symbols `2600–26FF` 與 Dingbats `2700–27BF`，扣掉已經是 emoji 的字元

**顯示相容性**：Emoji 18 的新字元，macOS 不一定已經支援。可以用 emojibase 的 `version` 欄位過濾，或在執行期用 CoreText 檢查字型能不能把該序列排成單一字形，無法顯示的就隱藏。

---

## 5. 搜尋與排序設計（建議）

1. **索引欄位與權重**：名稱（en label + zh-hant label）＞ 自訂關鍵字 ＞ tags ＞ shortcodes ＞ 分類名稱。
2. **正規化**：NFKC、轉小寫、去除變音符號。去掉 `:` 前後綴，讓 `:thumbsup:` 也能搜。
3. **匹配分級**（分數由高到低）：
   1. 名稱完全相同
   2. 名稱前綴
   3. 名稱中某個單字的前綴
   4. 關鍵字或 tag 完全相同
   5. 關鍵字或 tag 前綴
   6. 子字串（中文沒有詞界，以這一級為主）
   7. （選用）錯字容忍的模糊比對
4. **多詞查詢**：每個詞都要命中（AND），總分取各詞分數加總。
5. **加權**：釘選的項目置頂。其餘依「分級分數 → frecency → Unicode 原始順序」排列。
6. **frecency 的單一數值做法**：Raycast 用 `frecencyDate` 排序，和 Mozilla 提出的「把分數存成日期」技巧一致。這是推論，Raycast 的實作細節看不到。
   - 分數定義為 `score(t) = e^{λ(d − t)}`，`d` 就是存下來的日期。
   - 使用一次後，更新成 `d' = now + ln(score(now) + 1) / λ`。
   - 依 `d` 由大到小排序，結果等同依目前分數排序，而且不用定期衰減。
   - λ 由半衰期決定，例如 7 天。
7. **效能**：約 2k 個 emoji 加 1–2k 個符號，全部放記憶體，每次按鍵重掃一次也不到 1ms。不需要 SQLite FTS。
8. **AI fallback**：
   - 觸發時機：結果為 0 筆，或使用者按 `Tab`。
   - 引擎：首選 Apple **Foundation Models**（`LanguageModelSession`，搭配 `@Generable` 結構化輸出）。輸出一律對回資料集驗證，濾掉幻覺。
   - 模型不可用（沒開 Apple Intelligence 或硬體不支援）時隱藏這個功能，或改走 Claude API（選用）。
   - 「Save AI-generated custom keywords」：使用 AI 結果時，把當次查詢存成自訂關鍵字。

---

## 6. macOS 系統整合要點

| 項目 | 做法 | 權限／注意 |
|---|---|---|
| 浮動面板 | `NSPanel`，設 `.nonactivatingPanel`，覆寫 `canBecomeKey` 回傳 true，level 設 `.floating`，collectionBehavior 設 `.canJoinAllSpaces` 與 `.fullScreenAuxiliary`，失去焦點時自動隱藏 | 不搶走前景 App 的 activation，貼上時比較單純 |
| 全域熱鍵 | Carbon `RegisterEventHotKey`，或 sindresorhus/KeyboardShortcuts | 不需要權限 |
| Globe 鍵熱鍵 | `CGEventTap` 監聽 `flagsChanged`，偵測 `secondaryFn` 單獨按下再放開 | 需要「輸入監控」或「輔助使用」權限。使用者要把「按下 🌐 鍵時」設成「不執行任何動作」 |
| 貼上到前景 App | 先記住 `NSWorkspace.frontmostApplication`。選取後：寫入 `NSPasteboard` → 關閉面板 → 啟用原 App → 用 `CGEvent` 送出 `⌘V`。可以稍後還原原本的剪貼簿 | 需要**輔助使用**權限，用 `AXIsProcessTrustedWithOptions` 跳出提示 |
| 替代貼上法 | `CGEventKeyboardSetUnicodeString` 直接「打」出 emoji | 不會蓋掉剪貼簿，但少數 App 不吃這種輸入 |
| 背景常駐 | 在 Info.plist 設 `LSUIElement`，加上選單列圖示，用 `SMAppService` 設定開機啟動 | — |
| 建置與簽章（無 Xcode） | 用 SwiftPM 建出執行檔，自己包成 `.app`（寫 Info.plist、`codesign`） | ad-hoc 簽章每次重建都會改變 → TCC 權限失效。**要在 Keychain 建一個固定的自簽 code-signing 憑證** |
| 本機 AI | `FoundationModels.framework`（SDK 26.2 已經有） | macOS 26、Apple Silicon，且要開啟 Apple Intelligence |

---

## 7. 技術路線比較

> **已決定**：採原生 Swift，架構沿用 `~/GitHub/purefuncinc/PhemeMurmur`，細節見 [../architecture.md](../architecture.md)。

| 路線 | 優點 | 缺點 | 評估 |
|---|---|---|---|
| **原生 Swift（AppKit + SwiftUI，SwiftPM）** | 最貼近 Raycast 體驗：啟動快、記憶體小、Apple Color Emoji 原生渲染；Foundation Models 可以直接用 | 沒有 Xcode，打包、簽章要自己寫腳本 | ✅ **推薦** |
| Raycast Extension（TS + React） | 開發最快，Grid、ActionPanel 都現成 | 必須依附 Raycast，不算復刻；拿不到原生貼上流程以外的控制權 | 只適合驗證搜尋邏輯 |
| Tauri（Rust + Web UI） | 可跨平台 | 本機沒有 Rust；NSPanel、熱鍵、貼上一樣要寫原生 plugin | 次選 |
| Electron | 生態成熟 | 肥大，啟動慢，不像系統工具 | ❌ |

---

## 8. MVP 範圍與里程碑（草案）

- **M1 資料與搜尋核心**
  - 寫轉檔腳本：emojibase（en + zh-hant）加上符號清單，產出一份精簡的 `emoji.json` 放進 bundle
  - 用 Swift package 實作搜尋與排序，並寫單元測試
- **M2 面板 UI**
  - NSPanel、搜尋框、LazyVGrid、方向鍵導航、分區標題、分類篩選
  - 全域熱鍵；Enter 貼上、`⌘↵` 複製
- **M3 個人化**
  - 釘選（含排序）、frecency、自訂關鍵字（`⌘E`）、預設膚色與單次膚色選擇、Copy Unicode
  - 設定頁：欄數、主動作、膚色
- **M4 進階**
  - 「Other Symbols」分類
  - AI Results（Foundation Models）與自動存成關鍵字
  - Globe 鍵熱鍵、開機啟動

**範圍外**：全系統的 inline `:` 自動完成。要做到得監看每個 App 的文字輸入（Accessibility 或輸入法），難度和權限需求都高。Raycast 本身也只在自家 UI 裡支援。

---

## 9. 決策紀錄

1. 技術路線：✅ 原生 Swift，架構沿用 PhemeMurmur（見 [../architecture.md](../architecture.md)）。
2. 搜尋語系：✅ 英文和繁中都支援（emoji.json 同時帶 en 與 zh-hant 資料）。
3. AI 建議：❌ 不做（2026-12-13 使用者決定）。原本預定放在 M4，用 Foundation Models。
4. 散布方式：比照 PhemeMurmur，使用自簽憑證，`make install` 會另外產出 dist zip。
5. 熱鍵：✅ `⌃⌘Space`。🌐 鍵熱鍵 ❌ 不做（2026-12-13 使用者決定）。
6. Other Symbols：✅ 第四階段完成，Unicode 區塊加上 CLDR 名稱（見 [../architecture.md](../architecture.md) §3）。

---

## 10. 來源

- Raycast Manual – Emoji & Symbols：https://manual.raycast.com/emoji-symbols
- Raycast Guide – How to Search and Insert Emoji on Mac：https://www.raycast.com/guides/how-to-search-emoji-on-mac
- Raycast Core Features – Emoji Picker：https://www.raycast.com/core-features/emoji-picker
- Raycast Changelog 1.65.0（AI Emoji Suggestions）：https://www.raycast.com/changelog/macos-v1/1-65-0
- Raycast Changelog 2.1（Inline Emoji Picker）：https://www.raycast.com/changelog/macos/2-1
- Raycast Changelog（1.73 / 1.74 自訂關鍵字）：https://www.raycast.com/changelog/macos/4
- emojibase：https://github.com/milesj/emojibase（npm `emojibase-data@18.0.0`）
- CLDR annotations：https://www.unicode.org/cldr/charts/48/annotations/ 、npm `cldr-annotations-full@49.0.0`
- Unicode 17.0 發布公告：https://blog.unicode.org/2025/09/unicode-170-release-announcement.html
- UTS #51 Unicode Emoji：https://unicode.org/reports/tr51/
- Apple Foundation Models：https://developer.apple.com/documentation/foundationmodels 、WWDC25 session 286 / 301
- CGEventTap 與全域熱鍵討論：https://developer.apple.com/forums/thread/735223
- Fn/Globe 鍵：https://tidbits.com/2023/11/16/the-hidden-secrets-of-the-fn-key/
- 參考用開源專案：zetcco/flamoji（NSPanel）、mikkelam/emoji-ninja、jaredly/qmoji、rgeraskin/emojiq（貼上與 Accessibility）
- 本機觀察：`/Applications/Raycast.app`（2.16.1）前端 bundle `main-window-*.js`、`emoji-picker-settings-view-*.js`、`emoji-popover-*.js`
