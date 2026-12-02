import AppKit
import BoseSystem
import Foundation
import OSLog

/// The zip a tester sends back: what bosectl saw, in files a developer can
/// read without the tester touching a terminal.
///
///     summary.txt            Mac, app, paired headphones, session state
///     headphones-scan.json   every function the headphones answer (bose-probe format)
///     bosectl.log            connection events (and .1, the previous file)
///     bosectl-protocol.log   every packet sent and received (and .1)
///     unified-log.txt        this run's detailed log, including feature errors
///     crash-*.ips            recent bosectl crash reports
enum DiagnosticReport {
    static let logsFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs")

    static var desktop: URL {
        FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
    }

    @MainActor static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func systemLines() -> [String] {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return [
            "bosectl \(version) (\(build))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Mac: \(sysctl("hw.model") ?? "unknown")",
            "created: \(Date().formatted(.iso8601))",
        ]
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// This process's own unified log for bosectl, which holds the detail the
    /// file log leaves out (feature load errors, timeouts).
    static func unifiedLog() -> String {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(matching: NSPredicate(format: "subsystem == %@", Log.subsystem))
        else { return "(unified log unavailable)" }
        let lines = entries.compactMap { entry -> String? in
            guard let log = entry as? OSLogEntryLog else { return nil }
            return "\(log.date.formatted(.iso8601)) [\(log.category)] \(log.composedMessage)"
        }
        return lines.suffix(5000).joined(separator: "\n")
    }

    static func crashReports(limit: Int = 5) -> [URL] {
        let folder = logsFolder.appendingPathComponent("DiagnosticReports")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return files.filter { $0.lastPathComponent.hasPrefix("bosectl") }
            .sorted { modified($0) > modified($1) }
            .prefix(limit).map { $0 }
    }

    /// Writes the report folder and zips it into `destination`, off the main
    /// thread (reading the unified log and zipping take a moment). Returns the zip.
    @concurrent static func save(summary: String, scan: Data?, to destination: URL) async throws -> URL {
        let files = FileManager.default
        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                               timeZone: .current, calendar: .current))
        let name = "bosectl-report-\(stamp)"
        let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = work.appendingPathComponent(name)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        try summary.write(to: folder.appendingPathComponent("summary.txt"), atomically: true, encoding: .utf8)
        if let scan { try scan.write(to: folder.appendingPathComponent("headphones-scan.json")) }
        try unifiedLog().write(to: folder.appendingPathComponent("unified-log.txt"), atomically: true, encoding: .utf8)
        for log in ["bosectl.log", "bosectl.log.1", "bosectl-protocol.log", "bosectl-protocol.log.1"] {
            let source = logsFolder.appendingPathComponent(log)
            if files.fileExists(atPath: source.path) {
                try? files.copyItem(at: source, to: folder.appendingPathComponent(log))
            }
        }
        for crash in crashReports() {
            try? files.copyItem(at: crash, to: folder.appendingPathComponent("crash-" + crash.lastPathComponent))
        }

        let zip = destination.appendingPathComponent(name + ".zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--keepParent", folder.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return zip
    }
}
