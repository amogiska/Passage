import Foundation
import CryptoKit

// One record per imported text, local to this copy of Passage. Do not store
// paths, names, passages or audio. Fingerprints are identifiers, not encryption.
final class SpeakerMemory {
    struct Assignment:Codable,Equatable {
        let slot:UInt8
        let profile:Int
    }
    private struct Record:Codable,Equatable {
        var version:Int = 1
        var names = [String:Assignment]()
        var turns = [String:String]()
        var overrides:[String:UInt8]?
    }
    private let lock = NSLock()
    private let url:URL?
    private var record = Record()
    private(set) var loaded = false
    private var failed = false
    var saveFailed:Bool { lock.withLock { failed } }
    private var answers = [String:String]()
    private static func hash(_ text:String) -> String {
        SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    init() { url = nil }
    init(source:String,folder:URL) {
        let path = folder.appendingPathComponent(Self.hash(source)+".json")
        url = path
        if let existing = Self.read(path) {
            record = existing
            loaded = true
        }
    }
    private static func read(_ path:URL) -> Record? {
        guard let data = try? Data(contentsOf:path),
              let saved = try? JSONDecoder().decode(Record.self,from:data), saved.version == 1,
              saved.names.values.allSatisfy({ (1...8).contains($0.slot) && (0...255).contains($0.profile) })
        else { return nil }
        return saved
    }
    private func key(_ name:String) -> String {
        Self.hash((url?.lastPathComponent ?? "")+"|"+name.lowercased().replacingOccurrences(of:"’",with:"'"))
    }
    // Two reader windows can be active on different chapters of one book.
    // Serialize read/merge/write on a separate inode since atomic saves rename.
    private func save(_ update:(inout Record) -> Void) {
        guard let url else { update(&record); return }
        do {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            let fd = open(folder.appendingPathComponent(".cast-lock").path,O_WRONLY|O_CREAT|O_NOFOLLOW,0o600)
            guard fd >= 0 else { failed = true; return }
            defer { close(fd) }
            guard flock(fd,LOCK_EX) == 0 else { failed = true; return }
            let disk = Self.read(url)
            var merged = disk ?? record
            update(&merged)
            if disk != merged {
                try JSONEncoder().encode(merged).write(to:url,options:.atomic)
            }
            record = merged
            failed = false
        } catch { failed = true }
    }
    func chosenVoice(_ name:String) -> UInt8? {
        lock.withLock {
            guard let value = record.overrides?[key(name)], (1...8).contains(value) else { return nil }
            return value
        }
    }
    func choose(_ slot:UInt8?,for name:String) {
        guard slot == nil || (1...8).contains(slot!) else { return }
        lock.withLock {
            save { target in
                var choices = target.overrides ?? [:]
                choices[key(name)] = slot
                target.overrides = choices
            }
        }
    }
    func reservedProfiles() -> [Set<Int>] {
        lock.withLock {
            var used = Array(repeating:Set<Int>(),count:9)
            for value in record.names.values { used[Int(value.slot)].insert(value.profile) }
            return used
        }
    }
    func assignment(_ name:String) -> Assignment? {
        lock.withLock { record.names.isEmpty ? nil : record.names[key(name)] }
    }
    func store(_ names:[String:UInt8],_ profiles:[String:Int]) {
        guard url != nil, !names.isEmpty else { return }
        lock.withLock {
            save { target in
                for (name,slot) in names where (1...8).contains(slot) {
                    let profile = profiles[name] ?? 0
                    target.names[key(name)] = Assignment(slot:slot,profile:profile > 0 ? 1+(profile-1)%255 : 0)
                }
            }
        }
    }
    func answer(_ id:String,candidates:[String]) -> String? {
        lock.withLock {
            if let answer = answers[id] { return answer }
            guard let token = record.turns[id] else { return nil }
            return candidates.first { key($0) == token }
        }
    }
    subscript(id:String) -> String? {
        get { lock.withLock { answers[id] } }
        set {
            lock.withLock {
                answers[id] = newValue
                if url != nil, let name = newValue, name != "Unknown" {
                    save { $0.turns[id] = key(name) }
                }
            }
            if let name = newValue, name != "Unknown" { NotificationCenter.default.post(name:.speakerResolved,object:self) }
        }
    }
}
extension Notification.Name { static let speakerResolved = Notification.Name("PassageSpeakerResolved") }
struct Casting {
    var memory = SpeakerMemory()
}
