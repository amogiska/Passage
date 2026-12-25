import Foundation

// Backends own the model layout, speaker mapping and worker command.
// The planner and cast cache only ever see stable logical role numbers.
protocol SpeechBackend {
    var id:String { get }
    var title:String { get }
    var directory:String { get }
    var voices:[String] { get }
    func ready(at root:URL) -> Bool
    func prepare(_ process:Process, at root:URL, bundle:Bundle) throws
}

enum VoiceRuntime {
    static let support = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("Passage",isDirectory:true)
    static let registered:[any SpeechBackend] = [MLXBackend.qwen,KokoroBackend(),MLXBackend.fish,MLXBackend.breeze]
    static func select(_ args:[String]) -> (any SpeechBackend)? {
        guard let index = args.firstIndex(of:"--speech-backend") else {
            // Legacy setup probes supply a Kokoro folder without an engine ID.
            if ProcessInfo.processInfo.environment["PASSAGE_CHECK_RUNTIME"] != nil { return KokoroBackend() }
            // Avoid accessing backend during its own initialization.
            return registered.first { engine in
                engine.ready(at:location(engine.id,fallback:support.appendingPathComponent(engine.directory)))
            } ?? registered[0]
        }
        guard args.indices.contains(index+1) else { return nil }
        return registered.first { $0.id == args[index+1] }
    }
    static let selected = select(CommandLine.arguments)
    static let backend = selected ?? registered[0]
    static func location(_ id:String,fallback:URL) -> URL {
        let env = ProcessInfo.processInfo.environment
        if let path = env["PASSAGE_"+id.uppercased()] ?? UserDefaults.standard.string(forKey:"local."+id),
           path.hasPrefix("/") { return URL(fileURLWithPath:path,isDirectory:true) }
        return fallback
    }
    static func folder(_ engine:any SpeechBackend) -> URL {
        if (CommandLine.arguments.contains("--check-voice") || CommandLine.arguments.contains("--test")),
           engine.id == backend.id, let path = ProcessInfo.processInfo.environment["PASSAGE_CHECK_RUNTIME"] {
            return URL(fileURLWithPath:path,isDirectory:true)
        }
        return location(engine.id,fallback:support.appendingPathComponent(engine.directory,isDirectory:true))
    }
    static func ready(_ engine:any SpeechBackend) -> Bool {
        engine.voices.count == 9 && engine.ready(at:folder(engine))
    }
    static var available:Bool { selected != nil && ready(backend) }
    static func configure(_ process:Process, backend:any SpeechBackend) throws {
        let root = folder(backend)
        guard ready(backend) else { throw ImportError.invalid }
        process.environment = ["PATH":"/usr/bin:/bin","HOME":root.path,"TMPDIR":FileManager.default.temporaryDirectory.path]
        try backend.prepare(process,at:root,bundle:.main)
    }
    static func validate(_ clip:Rendered, role:Int, backend:any SpeechBackend = backend) throws {
        guard backend.voices.indices.contains(role), !clip.wav.isEmpty, !clip.starts.isEmpty,
              clip.voice.replacingOccurrences(of:"_",with:" ") == backend.voices[role],
              clip.starts.allSatisfy({$0.isFinite && $0 >= 0}),
              zip(clip.starts,clip.starts.dropFirst()).allSatisfy({ $0 <= $1 })
        else { throw ImportError.invalid }
    }
}
