#!/usr/bin/env swift
// Moves every clipboard history item back in time, to test Keep History For without waiting.
//
//   swift scripts/age_clipboard_history.swift [days]   (default 2)
//
// Quit Squire first: it keeps the history in memory and would write it back over this change.

import AppKit

let days = CommandLine.arguments.count > 1 ? Double(CommandLine.arguments[1]) : 2
guard let days, days > 0 else {
    FileHandle.standardError.write("Usage: swift scripts/age_clipboard_history.swift [days]\n".data(using: .utf8)!)
    exit(2)
}
guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.jianminhuang.Squire").isEmpty else {
    FileHandle.standardError.write("Squire is running. Quit it from its menu first, then run this again.\n".data(using: .utf8)!)
    exit(1)
}

let url = FileManager.default.homeDirectoryForCurrentUser
    .appending(path: "Library/Application Support/Squire/clipboard-history.json")
guard let data = FileManager.default.contents(atPath: url.path),
      var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      var items = root["items"] as? [[String: Any]]
else {
    FileHandle.standardError.write("Can't read \(url.path)\n".data(using: .utf8)!)
    exit(1)
}

let shift = days * 86_400
for index in items.indices {
    for key in ["first-copied", "last-copied"] {
        if let time = items[index][key] as? Double {
            items[index][key] = time - shift
        }
    }
}
root["items"] = items
let output = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
// Written in place, not atomically, so the file keeps its owner-only permissions.
try output.write(to: url)

let pinned = items.filter { $0["pinned"] as? Bool == true }.count
print("Moved \(items.count) items (\(pinned) pinned) back \(days.formatted()) days in \(url.path).")
