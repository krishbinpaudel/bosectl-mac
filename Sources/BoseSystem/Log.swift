import BoseKit
import Foundation
import os
import Synchronization

/// Logging: unified logging for everything, plus a capped plain-text file
/// (`~/Library/Logs/bosectl.log`) that users can attach to bug reports.
///
/// Lower layers take a `Logger` and stay free of file I/O; the app records
/// user-relevant events through `Log.record`, which writes both.
public enum Log {
    public static let subsystem = "io.github.krishbinpaudel.bosectl"

    public static let transport = Logger(subsystem: subsystem, category: "transport")
    public static let session = Logger(subsystem: subsystem, category: "session")
    public static let system = Logger(subsystem: subsystem, category: "system")
    public static let ui = Logger(subsystem: subsystem, category: "ui")

    public static func feature(_ id: FeatureID) -> Logger {
        Logger(subsystem: subsystem, category: "feature.\(id.rawValue)")
    }

    /// Whether `record` also appends to the shareable file. Off by default so
    /// tests and tools never touch the user's log; the app turns it on at launch.
    public static var writesFile: Bool { fileEnabled.load(ordering: .relaxed) }
    public static func enableFileLogging() { fileEnabled.store(true, ordering: .relaxed) }
    private static let fileEnabled = Atomic<Bool>(false)

    public static let file = FileLogSink(
        url: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/bosectl.log")
    )

    /// Every packet to and from the headphones (see `TracingByteChannel`),
    /// kept apart so the main log stays readable.
    public static let protocolFile = FileLogSink(
        url: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/bosectl-protocol.log")
    )

    /// Logs to unified logging and appends to the shareable file.
    public static func record(_ message: String, to logger: Logger = system, level: OSLogType = .default) {
        logger.log(level: level, "\(message, privacy: .public)")
        if writesFile { file.write(message) }
    }
}

/// Append-only, size-capped log file. On overflow the file is moved to
/// `<name>.1` (replacing any previous one) and a new file is started.
public final class FileLogSink: Sendable {
    private let url: URL
    private let maxBytes: Int
    private let lock = Mutex(())

    public init(url: URL, maxBytes: Int = 1_000_000) {
        self.url = url
        self.maxBytes = maxBytes
    }

    public func write(_ message: String) {
        let line = "\(Date().formatted(.iso8601)) \(message)\n"
        let data = Data(line.utf8)
        lock.withLock { _ in
            let manager = FileManager.default
            try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let size = (try? manager.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            if size + data.count > maxBytes {
                let rotated = URL(fileURLWithPath: url.path + ".1")
                try? manager.removeItem(at: rotated)
                try? manager.moveItem(at: url, to: rotated)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url)
            }
        }
    }

    /// The last `count` lines of the current file.
    public func tail(_ count: Int) -> [String] {
        lock.withLock { _ in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return Array(text.split(separator: "\n", omittingEmptySubsequences: true).suffix(count).map(String.init))
        }
    }
}
