import Foundation

struct InstallFailure: LocalizedError {
    let message:String
    init(_ message:String) { self.message = message }
    var errorDescription:String? { message }
}

struct InstallPlan {
    let payload:URL
    let resources:URL
    let home:URL
    var cache:URL { home.appendingPathComponent(".cache/fluidaudio/Models") }
    var destination:URL { home.appendingPathComponent("Applications/Passage.app") }
    var support:URL { home.appendingPathComponent("Library/Application Support/Passage") }
    var runtime:URL { support.appendingPathComponent("Kokoro-1.0") }
    var hasRuntime:Bool { FileManager.default.fileExists(atPath:runtime.path) }
    var hasApp:Bool { FileManager.default.fileExists(atPath:destination.path) }
    static func current() -> InstallPlan {
        return InstallPlan(payload:Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Passage.app"),
                           resources:Bundle.main.resourceURL!,home:FileManager.default.homeDirectoryForCurrentUser)
    }
}

final class Installation {
    let plan:InstallPlan
    private let fm = FileManager.default
    private let lock = NSLock()
    private var child:Process?
    private var stopped = false
    private var committing = false
    var progress:(Double,String)->Void = { _,_ in }
    let selected:Set<String>
    private var modelIndex = 0
    func modelProgress(_ fraction:Double,_ label:String) {
        progress(0.1+0.84*(Double(modelIndex)+min(1,fraction)*0.9)/Double(selected.count),label)
    }
    init(_ plan:InstallPlan,selected:Set<String> = SpeechChoice.initial) { self.plan = plan; self.selected = selected }

    func cancel() {
        lock.withLock {
            guard !committing else { return }
            stopped = true
            if let child, child.isRunning { child.terminate() }
        }
    }
    func check() throws {
        if lock.withLock({stopped}) { throw CancellationError() }
    }
    // Older curl versions apply --max-filesize to discarded redirect bodies
    // as well. Allow bounded overhead, then verify the exact payload separately.
    static func transferLimit(_ bytes:Int) -> Int {
        min(bytes, Int.max - 65536) + 65536
    }
    func download(_ source:String, to partial:URL, size:Int, label:String) throws {
        try check()
        try run(URL(fileURLWithPath:"/usr/bin/curl"),[
            "-q","--proto","=https","--proto-redir","=https","-fsSL",
            "--retry","3","--connect-timeout","30","--speed-time","90","--speed-limit","1024",
            "--max-filesize",String(Self.transferLimit(size)),source,"-o",partial.path
        ],"Could not download "+label+". Retry setup to reuse verified files.")
        try check()
        let info = try partial.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard info.isRegularFile == true, info.fileSize == size else {
            throw InstallFailure("Unexpected file size for "+label+". Retry setup.")
        }
    }
    func run(_ exe:URL,_ args:[String],_ hint:String,engine:SpeechChoice? = nil) throws {
        let task = Process(), output = Pipe()
        task.executableURL = exe
        task.arguments = args
        task.environment = ["HOME":plan.home.path, "PATH":"/usr/bin:/bin:/usr/sbin:/sbin",

                            "TMPDIR":fm.temporaryDirectory.path, "HF_HUB_DISABLE_TELEMETRY":"1"]
        if let engine {
            task.environment?["PASSAGE_CHECK_RUNTIME"] = plan.support.appendingPathComponent(engine.folder).path
            task.environment?["PASSAGE_VENV"] = venv.path
        }
        task.standardOutput = output
        task.standardError = output
        task.standardInput = FileHandle.nullDevice
        try lock.withLock {
            if stopped { throw CancellationError() }
            try task.run()
            child = task
        }
        defer { lock.withLock { child = nil } }
        var pending = Data(), last = ""
        while true {
            let data = output.fileHandleForReading.availableData
            if data.isEmpty { break }
            pending.append(data)
            while let end = pending.firstIndex(of:10) {
                let line = String(decoding:pending[..<end],as:UTF8.self)
                pending.removeSubrange(...end)
                #if INSTALLER_CHECK
                if !line.contains("https:") { print(String(line.prefix(180))) }
                #endif
                if !line.isEmpty && !line.hasPrefix("subprocess.") && !line.hasPrefix(" ") &&
                    !line.contains("Traceback") && !line.contains("https:") { last = String(line.prefix(200)) }
            }
        }
        task.waitUntilExit()
        try check()
        if task.terminationStatus != 0 {

            if last.contains("Checksum mismatch") { throw InstallFailure("A voice file failed verification. Please retry.") }
            throw InstallFailure(hint + (last.isEmpty || last.contains("https:") ? "" : "\n"+last))
        }
    }
    private func signature(_ url:URL) throws {
        try run(URL(fileURLWithPath:"/usr/bin/codesign"),["--verify","--deep","--strict",url.path],
                url == plan.destination ? "The existing app could not be verified. Move it aside and retry." :
                "Passage failed its signature check. Get a fresh copy of the installer.")
    }

    func install(allowDownload:Bool) throws {
        try check()
        progress(0.04,"Checking the app signature")
        try signature(plan.payload)
        let alreadyInstalled = plan.hasApp
        if alreadyInstalled {
            try signature(plan.destination)
            let signature = "Contents/_CodeSignature/CodeResources"
            guard fm.contentsEqual(atPath:plan.destination.appendingPathComponent(signature).path,
                                   andPath:plan.payload.appendingPathComponent(signature).path),
                  fm.contentsEqual(atPath:plan.destination.appendingPathComponent("Contents/MacOS/Passage").path,
                                   andPath:plan.payload.appendingPathComponent("Contents/MacOS/Passage").path)
            else { throw InstallFailure("Another Passage build is in your Applications folder. Move it aside before installing.") }
        }
        let apps = plan.destination.deletingLastPathComponent()
        try fm.createDirectory(at:apps,withIntermediateDirectories:true)
        let stage = apps.appendingPathComponent(".Passage-"+UUID().uuidString)
        try fm.createDirectory(at:stage,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:stage) }
        let candidate = stage.appendingPathComponent("Passage.app")
        try fm.copyItem(at:plan.payload,to:candidate)
        try signature(candidate)
        let bytes = try neededBytes()
        guard bytes == 0 || allowDownload else { throw InstallFailure("Please approve the download before installation.") }
        if selected != ["kokoro"] && !hasEnvironment {
            guard allowDownload,let python else { throw InstallFailure("Python 3.12 is required for MLX.") }
            progress(0.08,"Preparing shared MLX Audio packages from PyPI")
            try run(python,["-I","-B",plan.resources.appendingPathComponent("runtime.py").path,"--dependencies-only"],
                    "Could not prepare the private MLX Audio environment.")
        }
        for (index,model) in choices.enumerated() {
            modelIndex = index
            if model.id == "kokoro" {
                try installKokoro(stage:stage,allowDownload:allowDownload)
            } else {
                try installMLX(model,stage:stage,allowDownload:allowDownload)
            }
            modelProgress(1,"Checking "+model.title+" with muted playback")
            try run(candidate.appendingPathComponent("Contents/MacOS/Passage"),["--check-voice","--speech-backend",model.id],
                    model.title+" playback failed. Check available memory and the local runtime.",engine:model)
        }
        try lock.withLock {
            if stopped { throw CancellationError() }
            committing = true
        }
        progress(0.96,"Finishing installation")
        if !alreadyInstalled {
            try fm.moveItem(at:candidate,to:plan.destination)
        } else {
            try signature(plan.destination)
        }
        progress(1,"Passage is ready")
    }
    private func installKokoro(stage:URL,allowDownload:Bool) throws {
        let manifest = try KokoroAssets.read(plan.resources)
        let total = manifest.files.reduce(0) { $0+$1.size }
        var done = 0
        try fm.createDirectory(at:plan.runtime,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        for file in manifest.files {
            try check()
            let fraction = Double(done) / Double(total)
            defer { done += file.size }
            if file.local(plan.runtime) != nil {
                modelProgress(fraction,"Verifying Kokoro v1.0")
                continue
            }
            let target = plan.runtime.appendingPathComponent(file.path)
            try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            let data:Data
            if let cached = file.local(plan.cache) {
                modelProgress(fraction,"Reusing local Kokoro files")
                data = cached
            } else {
                guard allowDownload else { throw InstallFailure("Kokoro needs additional files. Review the download to continue.") }
                modelProgress(fraction, "Downloading Kokoro · "+file.remote)
                let url = "https://huggingface.co/FluidInference/kokoro-82m-coreml/resolve/"+manifest.revision+"/"+file.remote
                let part = stage.appendingPathComponent("asset.partial")
                try download(url,to:part,size:file.size,label:"Kokoro · "+file.remote)
                data = try file.decode(Data(contentsOf:part))
            }
            try check()
            try data.write(to:target,options:.atomic)
        }
    }
}
