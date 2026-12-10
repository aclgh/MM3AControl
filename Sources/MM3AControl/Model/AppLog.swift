import Foundation
import os

enum AppLogCategory: String {
    case app
    case hid
    case audio
    case input
}

/// Unified `os.Logger` + thread-safe in-memory ring buffer for diagnostic export.
enum AppLog {
    private static let subsystem = "com.aclgh.MM3AControl"
    private static let appLogger = Logger(subsystem: subsystem, category: "app")
    private static let hidLogger = Logger(subsystem: subsystem, category: "hid")
    private static let audioLogger = Logger(subsystem: subsystem, category: "audio")
    private static let inputLogger = Logger(subsystem: subsystem, category: "input")

    private static let lock = NSLock()
    private static var ringBuffer: [String] = []
    private static let maxEntries = 300
    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func info(_ message: String, category: AppLogCategory = .app) {
        logger(for: category).info("\(message, privacy: .public)")
        append(level: "INFO", category: category, message: message)
    }

    static func warning(_ message: String, category: AppLogCategory = .app) {
        logger(for: category).warning("\(message, privacy: .public)")
        append(level: "WARN", category: category, message: message)
    }

    static func error(_ message: String, category: AppLogCategory = .app) {
        logger(for: category).error("\(message, privacy: .public)")
        append(level: "ERROR", category: category, message: message)
    }

    static func recentLogsText() -> String {
        lock.lock()
        let lines = ringBuffer
        lock.unlock()
        return lines.isEmpty ? "(no log entries)" : lines.joined(separator: "\n")
    }

    private static func logger(for category: AppLogCategory) -> Logger {
        switch category {
        case .app: return appLogger
        case .hid: return hidLogger
        case .audio: return audioLogger
        case .input: return inputLogger
        }
    }

    private static func append(level: String, category: AppLogCategory, message: String) {
        lock.lock()
        let ts = timestampFormatter.string(from: Date())
        ringBuffer.append("[\(ts)] [\(level)] [\(category.rawValue)] \(message)")
        if ringBuffer.count > maxEntries {
            ringBuffer.removeFirst(ringBuffer.count - maxEntries)
        }
        lock.unlock()
    }
}
