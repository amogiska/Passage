import Foundation

// MLX engines share the interpreter, never model state or generated speech.
// checkpoint is a folder containing config.json. Python scripts ship in the app.
struct MLXBackend:SpeechBackend {
    let id:String
    let title:String
    let directory:String
    let voices:[String]
    let modelType:String
    let worker:String
    let required:[String]
    let notice:String
    let summary:String
    let repository:String
    var source:URL { URL(string:"https://huggingface.co/mlx-community/"+repository)! }
    static let fish = MLXBackend(id:"fish",title:"Fish Audio Drama 3",directory:"Drama3",
        voices:["Reed","Iris","Atlas","Lily","Flint","Ember","Vale","June","Ash"],
        modelType:"fish_drama3",worker:"fish_worker",
        required:["tokenizer.json","codec.safetensors"] + (1...6).map { String(format:"model-%05d.safetensors",$0) },
        notice:"Built with Fish Audio · Fish Audio Community License",
        summary:"Dramatic cues · 4-bit · 23.8 GB",repository:"fish-audio-drama-3-4bit")
    static let breeze = MLXBackend(id:"breeze",title:"Breeze TTS 2",directory:"Breeze2",
        voices:["Storyteller","Iris","Rowan","Lily","Arthur","Grace","Theo","Hazel","Finn"],
        modelType:"breeze_tts",worker:"breeze_worker",
        required:["tokenizer.json","audio_tokenizer/config.json","audio_tokenizer/model.safetensors",
                  "model-00001-of-00002.safetensors","model-00002-of-00002.safetensors"],
        notice:"Research and noncommercial use only, including audio output.",
        summary:"Directed character voices · BF16 · 7.6 GB",repository:"Breeze-TTS-2-mlx")
    static var python:URL {
        VoiceRuntime.location("venv",fallback:VoiceRuntime.support.appendingPathComponent("Runtime/venv"))
            .appendingPathComponent("bin/python")
    }
    // Inspect package metadata without executing code from a chosen folder.
    static func supports(_ python:URL,type:String? = nil) -> Bool {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath:python.path) else { return false }
        let lib = python.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib")
        let versions = (try? fm.contentsOfDirectory(at:lib,includingPropertiesForKeys:nil)) ?? []
        return versions.filter { $0.lastPathComponent.hasPrefix("python3.") }.contains { folder in
            let models = folder.appendingPathComponent("site-packages/mlx_audio/tts/models")
            return fm.fileExists(atPath:models.appendingPathComponent(type.map { $0+"/__init__.py" } ?? "").path)
        }
    }
    func matches(_ root:URL) -> Bool {
        guard let data = try? Data(contentsOf:root.appendingPathComponent("config.json")),
              let config = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              config["model_type"] as? String == modelType,
              id != "qwen" || config["tts_model_type"] as? String == "custom_voice" else { return false }
        return (required + ["tokenizer_config.json"]).allSatisfy {
            let path = root.appendingPathComponent($0)
            guard let info = try? path.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey]) else { return false }
            return info.isRegularFile == true && (info.fileSize ?? 0) > 0
        }
    }
    func ready(at root:URL) -> Bool {
        Self.supports(Self.python,type:modelType) && matches(root)
    }
    func prepare(_ process:Process, at root:URL, bundle:Bundle) throws {
        guard let script = bundle.url(forResource:worker,withExtension:"py") else { throw ImportError.invalid }
        process.executableURL = Self.python
        process.arguments = ["-I","-B",script.path,root.path]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.environment?.merge(["HOME":FileManager.default.temporaryDirectory.path,
            "HF_HUB_OFFLINE":"1","TRANSFORMERS_OFFLINE":"1","HF_HUB_DISABLE_TELEMETRY":"1",
            "TOKENIZERS_PARALLELISM":"false"]) { _,new in new }
    }
}
