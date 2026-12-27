import Foundation

// Verify one model at a time with real verified assets supplied by the tester.
// Never expose the other engines or the user's actual support folder to the app.
@main struct SelectedInstallerCheck {
    static let engines = [
        ("kokoro","Kokoro-1.0","Kokoro v1.0"),
        ("qwen","Runtime/model","Qwen3-TTS"),
        ("breeze","Breeze2","Breeze TTS 2"),
        ("fish","Drama3","Fish Audio Drama 3")
    ]
    static let fm = FileManager.default
    static func main() {
        setbuf(stdout,nil)
        do {
            let args = CommandLine.arguments
            let fresh = args.count == 9 && args[7] == "--approved-network-test" &&
                engines.contains { $0.0 == args[8] }
            guard args.count == 7 || fresh else { throw InstallFailure("Use bash Checks/selected-installer.sh") }
            let contents = URL(fileURLWithPath:args[1]).appendingPathComponent("Contents")
            let venv = URL(fileURLWithPath:args[2],isDirectory:true)
            for ((id,_,title),path) in zip(engines,args.dropFirst(3)) {
                if fresh && id != args[8] { continue }
                let begin = Date()
                print(fresh ? "TEST fresh network install" : "TEST offline install",id)
                try check(id,title:title,source:URL(fileURLWithPath:path,isDirectory:true),venv:venv,contents:contents,download:fresh)
                print("PASS",id,"only, installed app auto-selected and played both voices in",
                      String(format:"%.2f",Date().timeIntervalSince(begin)),"seconds including setup")
            }
        } catch {
            print("FAIL",error.localizedDescription)
            exit(1)
        }
    }

    static func check(_ id:String,title:String,source:URL,venv:URL,contents:URL,download:Bool) throws {
        let home = URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("build/Single Model "+UUID().uuidString)
        try fm.createDirectory(at:home,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:home) }
        let plan = InstallPlan(payload:contents.appendingPathComponent("Helpers/Passage.app"),
                               resources:contents.appendingPathComponent("Resources"),home:home)
        func link(_ origin:URL,to destination:URL) throws {
            var directory:ObjCBool = false
            guard fm.fileExists(atPath:origin.path,isDirectory:&directory), directory.boolValue else {
                throw InstallFailure("Missing local test fixture at "+origin.path)
            }
            try fm.createDirectory(at:destination.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.createSymbolicLink(at:destination,withDestinationURL:origin)
        }
        let runtime = plan.support.appendingPathComponent("Runtime/venv")
        let targets = Dictionary(uniqueKeysWithValues:engines.map { ($0.0,plan.support.appendingPathComponent($0.1)) })
        // First check the size announced to a new user, without downloading.
        let fresh = try Installation(plan,selected:[id]).neededBytes()
        guard fresh > 0, !plan.hasApp else { throw InstallFailure("Fresh install did not request consent for "+id) }
        print("Fresh bytes",fresh)
        let installation = Installation(plan,selected:[id])
        if !download {
            if id != "kokoro" { try link(venv,to:runtime) }
            try link(source,to:targets[id]!)
            let missing = try installation.neededBytes()
            guard missing == 0 else { throw InstallFailure("Existing "+id+" still requires \(missing) bytes") }
        }
        try installation.install(allowDownload:download)
        guard try installation.neededBytes() == 0 else { throw InstallFailure("Incomplete install for "+id) }
        guard plan.hasApp, fm.fileExists(atPath:runtime.path) == (id != "kokoro") else {
            throw InstallFailure("Incorrect application or shared runtime for "+id)
        }
        var env = ["HOME":home.path,"PATH":"/usr/bin:/bin","TMPDIR":fm.temporaryDirectory.path,
                   "PASSAGE_VENV":runtime.path,"HF_HUB_OFFLINE":"1","TRANSFORMERS_OFFLINE":"1"]
        for (engine,target) in targets {
            guard fm.fileExists(atPath:target.path) == (engine == id) else {
                throw InstallFailure("Unexpected model folder state for "+engine+" while installing "+id)
            }
            env["PASSAGE_"+engine.uppercased()] = target.path
        }
        // No --speech-backend, PASSAGE_CHECK_RUNTIME or persisted path overrides.
        let task = Process(), output = Pipe()
        task.environment = env
        task.arguments = ["--check-voice"]
        task.executableURL = plan.destination.appendingPathComponent("Contents/MacOS/Passage")
        task.standardOutput = output
        task.standardInput = FileHandle.nullDevice
        try task.run()
        let report = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        task.waitUntilExit()
        print(report,terminator:"")
        guard task.terminationStatus == 0, report.contains("Playback check passed "+title+" ") else {
            throw InstallFailure("Installed app failed automatic playback for "+title)
        }
    }
}
