import Foundation
import CryptoKit

struct SpeechChoice {
    let id:String, title:String, detail:String, sizeLabel:String, folder:String
    static let initial:Set<String> = ["qwen"]
    static let all = [
        SpeechChoice(id:"qwen",title:"Qwen3-TTS",detail:"Recommended for character narration · 1.7B CustomVoice 8-bit",sizeLabel:"3.1 GB",folder:"Runtime/model"),
        SpeechChoice(id:"kokoro",title:"Kokoro v1.0",detail:"Fast, lightweight narration. No Python required.",sizeLabel:"166 MB",folder:"Kokoro-1.0"),
        SpeechChoice(id:"breeze",title:"Breeze TTS 2",detail:"Designed character voices and emotion · BF16",sizeLabel:"7.6 GB",folder:"Breeze2"),
        SpeechChoice(id:"fish",title:"Fish Audio Drama 3",detail:"Dramatic acting cues · 4-bit · High memory use",sizeLabel:"23.8 GB",folder:"Drama3")
    ]
}

struct WeightManifest:Decodable {
    let repo:String, revision:String, files:[Weight]
    struct Weight:Decodable {
        let path:String, digest:String, size:Int
        func present(_ url:URL) -> Bool {
            guard let info = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]) else { return false }
            return info.isRegularFile == true && info.fileSize == size
        }
        func verified(_ url:URL,check:() throws -> Void) throws -> Bool {
            guard present(url) else { return false }
            let input = try FileHandle(forReadingFrom:url)
            defer { try? input.close() }
            var hash = SHA256()
            while let bytes = try input.read(upToCount:4<<20), !bytes.isEmpty {
                try check()
                hash.update(data:bytes)
            }
            return hash.finalize().map { String(format:"%02x",$0) }.joined() == digest
        }
    }
    static func load(_ resources:URL,id:String) throws -> Self {
        let data = try Data(contentsOf:resources.appendingPathComponent("optional.json"))
        let entries = try JSONDecoder().decode([String:Self].self,from:data)
        guard let entry = entries[id],entry.repo.hasPrefix("mlx-community/"),
              entry.revision.count == 40,!entry.files.isEmpty,
              entry.files.allSatisfy({ !$0.path.hasPrefix("/") && !$0.path.contains("..") && $0.size > 0 && $0.digest.count == 64 })
        else { throw InstallFailure("Invalid model manifest.") }
        return entry
    }
}

extension Installation {
    var choices:[SpeechChoice] { SpeechChoice.all.filter { selected.contains($0.id) } }
    var venv:URL { plan.support.appendingPathComponent("Runtime/venv") }
    var python:URL? {
        ["/opt/homebrew/bin/python3.12","/Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12",
         "/usr/local/bin/python3.12","/opt/local/bin/python3.12"].first {
            FileManager.default.isExecutableFile(atPath:$0)
         }.map { URL(fileURLWithPath:$0) }
    }
    var hasEnvironment:Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath:venv.appendingPathComponent("bin/python").path) &&
            fm.fileExists(atPath:venv.appendingPathComponent("lib/python3.12/site-packages/mlx_audio/tts/models").path)
    }
    func neededBytes() throws -> Int {
        guard !selected.isEmpty,choices.count == selected.count else { throw InstallFailure("Choose at least one speech model.") }
        var total = 0
        if selected != ["kokoro"] && !hasEnvironment {
            guard python != nil else { throw InstallFailure("These models require native Python 3.12. Choose Kokoro alone to continue without Python.") }
            total = 1 // Enables download consent even when only dependencies are missing.
        }
        for model in choices {
            if model.id == "kokoro" {
                total += try KokoroAssets.read(plan.resources).needed(plan)
            } else {
                let folder = plan.support.appendingPathComponent(model.folder)
                for file in try WeightManifest.load(plan.resources,id:model.id).files {
                    if !file.present(folder.appendingPathComponent(file.path)) { total += file.size }
                }
            }
        }
        return total
    }
    func installMLX(_ model:SpeechChoice,stage:URL,allowDownload:Bool) throws {
        let manifest = try WeightManifest.load(plan.resources,id:model.id)
        let folder = plan.support.appendingPathComponent(model.folder)
        let total = manifest.files.reduce(0) { $0 + $1.size }
        var done = 0
        for file in manifest.files {
            try check()
            defer { done += file.size }
            let target = folder.appendingPathComponent(file.path)
            let fraction = Double(done)/Double(total)
            modelProgress(fraction,"Verifying "+model.title+" · "+file.path)
            if try file.verified(target,check:check) { continue }
            guard !file.present(target) else {
                throw InstallFailure("Checksum mismatch for "+file.path+". Move the damaged file aside before retrying.")
            }
            guard allowDownload else { throw InstallFailure("Missing model file. Review the download to continue.") }
            let source = "https://huggingface.co/"+manifest.repo+"/resolve/"+manifest.revision+"/"+file.path
            let partial = stage.appendingPathComponent(UUID().uuidString)
            modelProgress(fraction,"Downloading "+model.title+" · "+file.path)
            try run(URL(fileURLWithPath:"/usr/bin/curl"),["-q","--proto","=https","--proto-redir","=https",
                "-fsSL","--retry","2","--connect-timeout","30","--speed-time","90","--speed-limit","1024",
                "--max-filesize",String(file.size),source,"-o",partial.path],"Download failed for "+model.title)
            guard try file.verified(partial,check:check) else { throw InstallFailure("Checksum mismatch for "+file.path) }
            try check()
            let fm = FileManager.default
            try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            // Never overwrite an existing, different checkpoint or a concurrent install.
            try fm.moveItem(at:partial,to:target)
        }
    }
}
