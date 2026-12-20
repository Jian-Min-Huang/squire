#!/usr/bin/env swift
// Builds Resources/emoji.json: emoji from an extracted emojibase-data npm package, then the
// Other Symbols (arrows, math, currency, shapes, Mac key symbols…) from Unicode blocks, named by
// CLDR annotations (cldr-annotations-full npm package) where CLDR has them.
// Usage: swift scripts/build_emoji_data.swift <emojibase package dir> <cldr package dir> <output json> <source label>
// Run through `make data`, which downloads and verifies the pinned packages first.
import Foundation

// MARK: - emojibase input

struct Skin: Decodable {
    let emoji: String
    /// A single tone (1...5) for uniform variants; nil for mixed-tone variants such as 🧑🏻‍🤝‍🧑🏼.
    let tone: Int?

    enum CodingKeys: String, CodingKey { case emoji, tone }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        emoji = try container.decode(String.self, forKey: .emoji)
        tone = try? container.decode(Int.self, forKey: .tone)
    }
}

struct SourceEmoji: Decodable {
    let emoji: String
    let hexcode: String
    let label: String
    let tags: [String]?
    let group: Int?
    let order: Int?
    let version: Double
    let skins: [Skin]?
}

/// Shortcode files map a hexcode to either one shortcode or a list of them.
struct Shortcodes: Decodable {
    let values: [String]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let one = try? container.decode(String.self) {
            values = [one]
        } else {
            values = try container.decode([String].self)
        }
    }
}

// MARK: - CLDR input

struct Annotation: Decodable {
    /// Keywords.
    let `default`: [String]?
    /// The name, one entry.
    let tts: [String]?
}

struct AnnotationFile: Decodable {
    struct Inner: Decodable {
        let annotations: [String: Annotation]
    }
    let annotations: Inner
}

// MARK: - emoji.json output (mirrors EmojiCore.Emoji)

struct OutputEmoji: Encodable {
    let emoji: String
    let name: String
    let nameZh: String
    let tags: [String]
    let tagsZh: [String]
    let shortcodes: [String]
    let category: String
    /// The five uniform skin-tone variants, light to dark; absent when the emoji has none.
    let tones: [String]?
    /// Emoji version for emoji, Unicode version for Other Symbols.
    let version: Double
}

/// emojibase group → app category. Group 0 and 1 merge, as in Apple's picker; group 2
/// (components: tone swatches, hair styles) is not offered on its own.
let categoryForGroup: [Int: String] = [
    0: "smileys_people",
    1: "smileys_people",
    3: "animals_nature",
    4: "food_drink",
    5: "travel_places",
    6: "activity",
    7: "objects",
    8: "symbols",
    9: "flags",
]

/// Display order, which is Apple's (activity before travel), not emojibase's group order, with
/// Raycast's Other Symbols last.
let categoryOrder = [
    "smileys_people", "animals_nature", "food_drink", "activity",
    "travel_places", "objects", "symbols", "flags", "other_symbols",
]

// MARK: - Other Symbols

/// Unicode blocks offered whole, apart from emoji and `excludedSymbols`.
let symbolBlocks: [ClosedRange<UInt32>] = [
    0x20A0...0x20CF, // Currency Symbols
    0x2100...0x214F, // Letterlike Symbols
    0x2150...0x218F, // Number Forms
    0x2190...0x21FF, // Arrows
    0x2200...0x22FF, // Mathematical Operators
    0x2300...0x23FF, // Miscellaneous Technical
    0x2460...0x24FF, // Enclosed Alphanumerics
    0x25A0...0x25FF, // Geometric Shapes
    0x2600...0x26FF, // Miscellaneous Symbols
    0x2700...0x27BF, // Dingbats
    0x27F0...0x27FF, // Supplemental Arrows-A
]

/// Characters from those blocks nobody picks from a grid: APL symbols, pieces for drawing tall
/// brackets and integrals, scan lines, dentistry notation.
let excludedSymbols: [ClosedRange<UInt32>] = [
    0x2320...0x2321, // top and bottom half integral
    0x2329...0x232A, // angle brackets, canonically the same as 〈 〉 U+3008/3009
    0x2336...0x237A, // APL functional symbols
    0x2395...0x2395, // APL functional symbol quad
    0x239B...0x23B3, // bracket and summation pieces
    0x23B7...0x23B7, // radical symbol bottom
    0x23BA...0x23BD, // horizontal scan lines
    0x23BE...0x23CC, // dentistry symbols
]

/// Characters outside those blocks: CLDR names them, or they are in `symbolExtras`.
let extraSymbols: [UInt32] = [0x00BC, 0x00BD, 0x00BE, 0x2423] // ¼ ½ ¾ ␣

/// Names and keywords CLDR doesn't have, for symbols people look for: the Mac key symbols shown
/// in menus, and common marks. `name` replaces the English name when the Unicode one is obscure
/// (⌘ is officially PLACE OF INTEREST SIGN); the replaced name stays a keyword.
///
/// Hand-written, not from CLDR or any other published source, and nothing records a check against
/// one. Who wrote them is unrecorded; inferred: the AI assistant that wrote this script for
/// emoji-picker. The author reviewed them in 2026-12 and kept them. `name` and `nameZh` win over
/// CLDR's when both exist. docs/architecture.md §8 has the details.
struct SymbolExtra {
    var name: String? = nil
    var tags: [String] = []
    var nameZh: String? = nil
    var tagsZh: [String] = []
}

let symbolExtras: [String: SymbolExtra] = [
    // Mac keys
    "⌘": SymbolExtra(name: "command key", tags: ["command", "cmd", "mac"], nameZh: "Command 鍵", tagsZh: ["指令鍵", "鍵盤"]),
    "⌥": SymbolExtra(tags: ["option", "opt", "alt", "mac"], nameZh: "Option 鍵", tagsZh: ["選項鍵", "鍵盤"]),
    "⌃": SymbolExtra(name: "control key", tags: ["control", "ctrl", "mac"], nameZh: "Control 鍵", tagsZh: ["控制鍵", "鍵盤"]),
    "⇧": SymbolExtra(tags: ["shift", "mac"], tagsZh: ["Shift 鍵", "鍵盤"]),
    "⇪": SymbolExtra(tags: ["caps lock", "mac"], tagsZh: ["大寫鎖定", "鍵盤"]),
    "⌫": SymbolExtra(tags: ["delete", "backspace", "mac"], nameZh: "刪除鍵", tagsZh: ["退格鍵", "鍵盤"]),
    "⌦": SymbolExtra(tags: ["forward delete", "delete", "mac"], nameZh: "向右刪除鍵", tagsZh: ["刪除鍵", "鍵盤"]),
    "⎋": SymbolExtra(name: "escape key", tags: ["escape", "esc", "mac"], nameZh: "Esc 鍵", tagsZh: ["跳出鍵", "鍵盤"]),
    "⏎": SymbolExtra(tags: ["return", "enter", "mac"], nameZh: "Return 鍵", tagsZh: ["Enter 鍵", "換行", "鍵盤"]),
    "↵": SymbolExtra(tags: ["return", "enter"], tagsZh: ["Enter 鍵", "換行", "鍵盤"]),
    "⇥": SymbolExtra(tags: ["tab", "mac"], tagsZh: ["Tab 鍵", "定位鍵", "鍵盤"]),
    "⇤": SymbolExtra(tags: ["back tab", "shift tab", "mac"], tagsZh: ["定位鍵", "鍵盤"]),
    "␣": SymbolExtra(tags: ["space", "spacebar"], nameZh: "空白鍵", tagsZh: ["空格", "鍵盤"]),
    "⌧": SymbolExtra(tags: ["clear", "mac"], nameZh: "清除鍵", tagsZh: ["鍵盤"]),
    "⇞": SymbolExtra(tags: ["page up"], tagsZh: ["上一頁", "鍵盤"]),
    "⇟": SymbolExtra(tags: ["page down"], tagsZh: ["下一頁", "鍵盤"]),
    "⏻": SymbolExtra(tags: ["power", "on off"], nameZh: "電源符號", tagsZh: ["電源", "開關"]),
    // Marks
    "✓": SymbolExtra(tags: ["tick", "check", "done"], nameZh: "勾號", tagsZh: ["打勾", "對", "正確"]),
    "✗": SymbolExtra(tags: ["cross", "wrong"], nameZh: "叉號", tagsZh: ["打叉", "錯", "錯誤"]),
    "✘": SymbolExtra(tags: ["cross", "wrong"], nameZh: "粗叉號", tagsZh: ["打叉", "錯", "錯誤"]),
    "✕": SymbolExtra(tags: ["cross", "close"], nameZh: "叉號", tagsZh: ["打叉", "關閉", "乘號"]),
    "☐": SymbolExtra(tags: ["checkbox", "unchecked"], nameZh: "空白方框", tagsZh: ["核取方塊", "方框"]),
    "☒": SymbolExtra(tags: ["checkbox"], nameZh: "打叉的方框", tagsZh: ["核取方塊", "方框", "打叉"]),
    "★": SymbolExtra(tags: ["star"], nameZh: "實心星星", tagsZh: ["星星", "星號"]),
    "☆": SymbolExtra(tags: ["star"], nameZh: "空心星星", tagsZh: ["星星", "星號"]),
    "♡": SymbolExtra(tags: ["heart", "love"], nameZh: "空心愛心", tagsZh: ["愛心", "紅心", "撲克牌"]),
    "♤": SymbolExtra(tags: ["spade", "cards"], nameZh: "空心黑桃", tagsZh: ["黑桃", "撲克牌"]),
    "♧": SymbolExtra(tags: ["club", "cards"], nameZh: "空心梅花", tagsZh: ["梅花", "撲克牌"]),
    "♢": SymbolExtra(tags: ["diamond", "cards"], nameZh: "空心方塊", tagsZh: ["方塊", "撲克牌"]),
    "♩": SymbolExtra(tags: ["music"], nameZh: "四分音符", tagsZh: ["音符", "音樂"]),
    "♫": SymbolExtra(tags: ["music"], nameZh: "兩個八分音符", tagsZh: ["音符", "音樂"]),
    "♬": SymbolExtra(tags: ["music"], nameZh: "兩個十六分音符", tagsZh: ["音符", "音樂"]),
    "℃": SymbolExtra(tags: ["celsius", "temperature"], nameZh: "攝氏度", tagsZh: ["攝氏", "溫度"]),
    "℉": SymbolExtra(tags: ["fahrenheit", "temperature"], nameZh: "華氏度", tagsZh: ["華氏", "溫度"]),
    "№": SymbolExtra(tags: ["number", "no"], nameZh: "編號符號", tagsZh: ["編號", "號碼"]),
    "℡": SymbolExtra(tags: ["telephone", "tel"], nameZh: "電話符號", tagsZh: ["電話"]),
    "\u{2126}": SymbolExtra(tags: ["ohm", "omega"], nameZh: "歐姆", tagsZh: ["電阻"]),
    "¼": SymbolExtra(tags: ["quarter"], nameZh: "四分之一", tagsZh: ["分數"]),
    "½": SymbolExtra(tags: ["half"], nameZh: "二分之一", tagsZh: ["一半", "分數"]),
    "¾": SymbolExtra(tags: ["three quarters"], nameZh: "四分之三", tagsZh: ["分數"]),
    "⅓": SymbolExtra(nameZh: "三分之一", tagsZh: ["分數"]),
    "⅔": SymbolExtra(nameZh: "三分之二", tagsZh: ["分數"]),
]

/// Chinese keywords for words of a symbol's English name, so 箭頭 or 星星 finds the symbols
/// CLDR doesn't translate. Hand-written like `symbolExtras`; only searched, never shown.
let chineseForWord: [String: [String]] = [
    "arrow": ["箭頭"], "arrows": ["箭頭"], "arrowhead": ["箭頭"], "harpoon": ["箭頭"],
    "star": ["星星"], "stars": ["星星"], "asterisk": ["星號"],
    "circle": ["圓形"], "circled": ["圓圈"],
    "square": ["方形"], "squared": ["方框"],
    "triangle": ["三角形"], "triangular": ["三角形"],
    "diamond": ["菱形"], "lozenge": ["菱形"],
    "heart": ["愛心"], "spade": ["黑桃"], "club": ["梅花"], "suit": ["撲克牌"],
    "chess": ["西洋棋"], "die": ["骰子"],
    "note": ["音符"], "notes": ["音符"], "music": ["音樂"],
    "fraction": ["分數"], "roman": ["羅馬數字"],
    "digit": ["數字"], "number": ["數字"], "parenthesized": ["括號"],
    "check": ["打勾"], "cross": ["十字"],
    "integral": ["積分"], "union": ["聯集"], "intersection": ["交集"],
    "subset": ["子集"], "superset": ["超集"],
    "pencil": ["鉛筆"], "scissors": ["剪刀"], "telephone": ["電話"],
    "snowflake": ["雪花"], "florette": ["花"], "flower": ["花"],
    "quotation": ["引號"], "parenthesis": ["括號"], "bracket": ["括號"],
]

/// Display order of Other Symbols: the groups people reach for most first, each in code point
/// order; everything else (Latin-1, punctuation, CJK brackets…) after them.
let symbolGroupOrder: [ClosedRange<UInt32>] = [
    0x2190...0x21FF, 0x27F0...0x27FF, // arrows
    0x2300...0x23FF,                  // technical: ⌘ ⌥ ⌃ ⎋ ⏎
    0x2200...0x22FF, 0x2A00...0x2AFF, // math
    0x20A0...0x20CF,                  // currency
    0x2100...0x218F,                  // letterlike, number forms: ℃ № ½ Ⅻ
    0x2460...0x24FF,                  // enclosed alphanumerics: ① ⓐ
    0x25A0...0x25FF,                  // geometric shapes
    0x2600...0x27BF,                  // miscellaneous symbols, dingbats
]

/// Chinese keywords for every symbol of a block. Hand-written like `symbolExtras`; only searched,
/// never shown.
let chineseForBlock: [(range: ClosedRange<UInt32>, tags: [String])] = [
    (0x20A0...0x20CF, ["貨幣"]),
    (0x2190...0x21FF, ["箭頭"]),
    (0x2200...0x22FF, ["數學"]),
    (0x25A0...0x25FF, ["形狀"]),
    (0x27F0...0x27FF, ["箭頭"]),
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func load<T: Decodable>(_ type: T.Type, _ path: String) -> T {
    guard let data = FileManager.default.contents(atPath: path) else {
        fail("cannot read \(path)")
    }
    do {
        return try JSONDecoder().decode(T.self, from: data)
    } catch {
        fail("cannot decode \(path): \(error)")
    }
}

// MARK: - main

let args = CommandLine.arguments
guard args.count == 5 else {
    fail("usage: build_emoji_data.swift <emojibase package dir> <cldr package dir> <output json> <source label>")
}
let packageDir = args[1]
let cldrDir = args[2]
let outputPath = args[3]
let sourceLabel = args[4]

let english = load([SourceEmoji].self, "\(packageDir)/en/data.json")
let chinese = load([SourceEmoji].self, "\(packageDir)/zh-hant/data.json")
let githubShortcodes = load([String: Shortcodes].self, "\(packageDir)/en/shortcodes/github.json")
let slackShortcodes = load([String: Shortcodes].self, "\(packageDir)/en/shortcodes/iamcal.json")

let chineseByHexcode = Dictionary(chinese.map { ($0.hexcode, $0) }, uniquingKeysWith: { first, _ in first })

var output: [(rank: Int, order: Int, emoji: OutputEmoji)] = []
var missingChinese: [String] = []

for source in english {
    guard let group = source.group, let category = categoryForGroup[group],
          let rank = categoryOrder.firstIndex(of: category) else { continue }

    let zh = chineseByHexcode[source.hexcode]
    if zh == nil { missingChinese.append(source.emoji) }

    var shortcodes: [String] = []
    for code in (githubShortcodes[source.hexcode]?.values ?? []) + (slackShortcodes[source.hexcode]?.values ?? [])
    where !shortcodes.contains(code) {
        shortcodes.append(code)
    }

    var tones: [String]?
    if let skins = source.skins, !skins.isEmpty {
        let uniform = (1...5).map { tone in skins.first { $0.tone == tone }?.emoji }
        guard uniform.allSatisfy({ $0 != nil }) else {
            fail("\(source.emoji) (\(source.hexcode)) lacks one of the five uniform skin tones")
        }
        tones = uniform.compactMap { $0 }
    }

    output.append((rank, source.order ?? Int.max, OutputEmoji(
        emoji: source.emoji,
        name: source.label,
        nameZh: zh?.label ?? "",
        tags: source.tags ?? [],
        tagsZh: zh?.tags ?? [],
        shortcodes: shortcodes,
        category: category,
        tones: tones,
        version: source.version
    )))
}

// MARK: Other Symbols

func withoutVariationSelector(_ text: String) -> String {
    var scalars = String.UnicodeScalarView()
    scalars.append(contentsOf: text.unicodeScalars.filter { $0.value != 0xFE0F })
    return String(scalars)
}

/// Keeps the first of each, in order.
func unique(_ list: [String]) -> [String] {
    var seen = Set<String>()
    return list.filter { seen.insert($0).inserted }
}

let cldrEnglish = load(AnnotationFile.self, "\(cldrDir)/annotations/en/annotations.json").annotations.annotations
let cldrChinese = load(AnnotationFile.self, "\(cldrDir)/annotations/zh-Hant/annotations.json").annotations.annotations

/// Every emoji already offered, without the emoji presentation selector, so ↔ (↔️) isn't offered twice.
let emojiTexts = Set(output.flatMap { [$0.emoji.emoji] + ($0.emoji.tones ?? []) }.map(withoutVariationSelector))

var candidates = Set(extraSymbols)
for block in symbolBlocks {
    candidates.formUnion(block)
}
for key in cldrEnglish.keys {
    // CLDR also names ASCII punctuation, which is on the keyboard anyway.
    if key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first, scalar.value >= 0xA0 {
        candidates.insert(scalar.value)
    }
}

let symbolRank = categoryOrder.firstIndex(of: "other_symbols")!
// Swift compares strings by canonical equivalence, so this also catches two code points that are
// the same character (OHM SIGN and GREEK CAPITAL LETTER OMEGA), which EmojiCatalog would reject.
var symbolTexts = Set<String>()
var usedExtras = Set<String>()
var symbolCount = 0, namedByCLDR = 0, withoutChineseName = 0

for value in candidates.sorted() {
    guard !excludedSymbols.contains(where: { $0.contains(value) }),
          let scalar = Unicode.Scalar(value),
          let unicodeName = scalar.properties.name?.lowercased(),
          // Emoji components (hair styles) and anything else emoji, which the emoji categories cover.
          !scalar.properties.isEmoji
    else { continue }
    let text = String(scalar)
    guard !emojiTexts.contains(text), symbolTexts.insert(text).inserted else { continue }

    let extra = symbolExtras[text] ?? SymbolExtra()
    if symbolExtras[text] != nil { usedExtras.insert(text) }
    let en = cldrEnglish[text]
    let zh = cldrChinese[text]

    let name = extra.name ?? en?.tts?.first ?? unicodeName
    var tags = (en?.default ?? []) + extra.tags
    if name != unicodeName {
        tags.append(unicodeName)
    }
    let nameZh = extra.nameZh ?? zh?.tts?.first ?? ""
    var tagsZh = (zh?.default ?? []) + extra.tagsZh
    for (range, blockTags) in chineseForBlock where range.contains(value) {
        tagsZh += blockTags
    }
    // A replaced Unicode name doesn't describe the symbol as people use it (⎋ is not an arrow).
    let describedBy = extra.name == nil ? unicodeName + " " + name : name
    let nameWords = Set(describedBy.split(whereSeparator: { !$0.isLetter }).map(String.init))
    for word in nameWords.sorted() {
        tagsZh += chineseForWord[word] ?? []
    }

    let version = scalar.properties.age.flatMap { Double("\($0.major).\($0.minor)") } ?? 0
    let group = symbolGroupOrder.firstIndex { $0.contains(value) } ?? symbolGroupOrder.count
    output.append((symbolRank, group << 21 | Int(value), OutputEmoji(
        emoji: text,
        name: name,
        nameZh: nameZh,
        tags: unique(tags),
        tagsZh: unique(tagsZh),
        shortcodes: [],
        category: "other_symbols",
        tones: nil,
        version: version
    )))
    symbolCount += 1
    if en?.tts?.first != nil { namedByCLDR += 1 }
    if nameZh.isEmpty { withoutChineseName += 1 }
}

let unusedExtras = Set(symbolExtras.keys).subtracting(usedExtras)
guard unusedExtras.isEmpty else {
    fail("symbolExtras lists characters that aren't offered: \(unusedExtras.sorted().joined(separator: " "))")
}

output.sort { ($0.rank, $0.order) < ($1.rank, $1.order) }

// One emoji per line keeps diffs readable when the data is regenerated.
let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
var lines: [String] = []
for entry in output {
    do {
        lines.append(String(decoding: try encoder.encode(entry.emoji), as: UTF8.self))
    } catch {
        fail("cannot encode \(entry.emoji.emoji): \(error)")
    }
}
let sourceJSON = String(decoding: try! encoder.encode(sourceLabel), as: UTF8.self)
let document = "{\n\"source\": \(sourceJSON),\n\"emojis\": [\n" + lines.joined(separator: ",\n") + "\n]\n}\n"

do {
    try document.write(toFile: outputPath, atomically: true, encoding: .utf8)
} catch {
    fail("cannot write \(outputPath): \(error.localizedDescription)")
}

var counts: [String: Int] = [:]
for entry in output { counts[entry.emoji.category, default: 0] += 1 }
print("Wrote \(output.count) entries to \(outputPath) (\(sourceLabel))")
for category in categoryOrder { print("  \(category): \(counts[category] ?? 0)") }
print("  with skin tones: \(output.filter { $0.emoji.tones != nil }.count)")
if !missingChinese.isEmpty {
    print("  missing zh-hant name: \(missingChinese.count) (\(missingChinese.prefix(10).joined(separator: " ")))")
}
print("  other symbols named by CLDR: \(namedByCLDR) of \(symbolCount); without a zh-hant name: \(withoutChineseName)")
