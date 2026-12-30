import Darwin
import Foundation

enum LocalWriteError: LocalizedError {
    case busy, conflict

    var errorDescription: String? {
        switch self {
        case .busy: return "其他窗口正在保存日程，请稍后重试。"
        case .conflict: return "这项日程已在其他窗口修改或删除。请先保留你的修改，再退出并重新打开胡桃日历。"
        }
    }
}

struct LocalEventStore {
    let file: URL
    var backups: URL { file.appendingPathExtension("backups") }

    func read() throws -> [Appointment] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let failure as CocoaError where failure.code == .fileReadNoSuchFile {
            return []
        }
        let events = try JSONDecoder().decode([Appointment].self, from: data)
        guard Set(events.map(\.id)).count == events.count, events.allSatisfy(\.valid) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return events.sorted { $0.start < $1.start }
    }

    // Lock a separate inode: an atomic replacement changes the inode of events.json.
    func update(id: UUID, expected: Appointment?, replacement: Appointment?) throws -> [Appointment] {
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lock = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard lock >= 0 else {
            if errno == EWOULDBLOCK { throw LocalWriteError.busy }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(lock) }

        // Merge changes to unrelated appointments, but never overwrite a stale edit.
        var latest = try read()
        let current = latest.first { $0.id == id }
        guard current == expected else { throw LocalWriteError.conflict }
        guard current != replacement else { return latest }
        if !latest.isEmpty { try backup() }
        latest.removeAll { $0.id == id }
        if let replacement {
            latest.append(replacement)
            latest.sort { $0.start < $1.start }
        }
        try JSONEncoder().encode(latest).write(to: file, options: .atomic)
        return latest
    }

    private func backup() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: backups, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        // Order by generation, even when several saves share a timestamp.
        let files = try fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: [.isRegularFileKey])
        let generations = files.compactMap { url -> Int? in
            guard url.pathExtension == "json",
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix("events-"), let n = Int(name.dropFirst(7)), n > 0,
                  name == "events-\(n)" else { return nil }
            return n
        }.sorted(by: >)
        func archive(_ n: Int) -> URL { backups.appendingPathComponent("events-\(n).json") }
        let latest = generations.first ?? 0
        guard latest < Int.max else { throw CocoaError(.fileWriteUnknown) }
        try fm.copyItem(at: file, to: archive(latest + 1))
        for old in generations.dropFirst(4) {
            try fm.removeItem(at: archive(old))
        }
    }
}
