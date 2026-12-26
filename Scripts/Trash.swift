import Foundation

// Run only through clean.sh after the checkout and folder checks.
let files = FileManager.default
let root = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    guard ["build", ".vendor"].contains(url.lastPathComponent),
          url.deletingLastPathComponent().path == root.path,
          try files.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory else {
        throw CocoaError(.fileWriteInvalidFileName)
    }
    try files.trashItem(at: url, resultingItemURL: nil)
    print("Moved \(url.lastPathComponent) to Trash")
}
