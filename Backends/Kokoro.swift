import Foundation

struct KokoroBackend:SpeechBackend {
    let id = "kokoro"
    let title = "Kokoro v1.0"
    let directory = "Kokoro-1.0"
    let voices = KokoroCast.names
    func ready(at root:URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath:root.appendingPathComponent("kokoro/g2p_vocab.json").path) &&
            KokoroCast.ids.allSatisfy { fm.fileExists(atPath:root.appendingPathComponent("kokoro-82m-coreml/ANE/"+$0+".bin").path) }
    }
    func prepare(_ process:Process, at root:URL, bundle:Bundle) throws {
        process.executableURL = bundle.bundleURL.appendingPathComponent("Contents/Helpers/KokoroVoice")
        process.arguments = [root.path]
    }
}
