import CoreText
import EmojiCore
import Foundation

/// Which emoji this Mac can draw. emoji.json can be newer than the installed Apple Color Emoji
/// (Emoji 18 on macOS 26.5, for example); those would show as boxes or as their component parts.
/// Other Symbols are text, drawn by whichever installed font has them.
enum EmojiRenderSupport {
    // CTFont is immutable and safe to share across threads.
    nonisolated(unsafe) private static let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 20, nil)
    nonisolated(unsafe) private static let textFont = CTFontCreateUIFontForLanguage(.system, 20, nil)!

    /// True when Apple Color Emoji draws `emoji` as one visible glyph. Unsupported code points fall
    /// back to another font (LastResort), and unsupported ZWJ sequences split into several visible
    /// glyphs. Supported sequences may carry extra zero-width glyphs (👩‍❤️‍👨 does), so only glyphs
    /// with an advance count.
    static func canRender(_ emoji: String) -> Bool {
        let attributed = NSAttributedString(
            string: emoji,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return false }
        var visibleGlyphs = 0
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String],
                  CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() else { return false }
            let runFont = value as! CTFont
            guard CTFontCopyPostScriptName(runFont) as String == "AppleColorEmoji" else { return false }

            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetAdvances(run, CFRange(location: 0, length: count), &advances)
            guard !glyphs.contains(0) else { return false }
            visibleGlyphs += advances.filter { $0.width > 0 }.count
        }
        return visibleGlyphs == 1
    }

    /// True when some installed font has a glyph for `symbol`; otherwise Core Text falls back to
    /// LastResort, which draws a placeholder box.
    static func canRenderSymbol(_ symbol: String) -> Bool {
        let attributed = NSAttributedString(
            string: symbol,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): textFont]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], !runs.isEmpty else { return false }
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String],
                  CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() else { return false }
            let runFont = value as! CTFont
            guard CTFontCopyPostScriptName(runFont) as String != "LastResort" else { return false }
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            guard !glyphs.contains(0) else { return false }
        }
        return true
    }

    /// `catalog` without the emoji and symbols this Mac can't draw; emoji whose toned variants
    /// can't be drawn keep only the plain form. Also returns how many entries were hidden.
    static func drawable(_ catalog: EmojiCatalog) throws -> (catalog: EmojiCatalog, hidden: Int) {
        var kept: [Emoji] = []
        for emoji in catalog.emojis {
            if emoji.isSymbol {
                if canRenderSymbol(emoji.emoji) {
                    kept.append(emoji)
                }
            } else if canRender(emoji.emoji) {
                let tonesDrawable = emoji.tones?.allSatisfy(canRender) ?? true
                kept.append(tonesDrawable ? emoji : emoji.withoutTones())
            }
        }
        let filtered = try EmojiCatalog(source: catalog.source, emojis: kept)
        return (filtered, catalog.emojis.count - kept.count)
    }
}
