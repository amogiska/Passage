import SwiftUI

@main struct InstallerCheck {
    @MainActor static func main() async throws {
        setbuf(stdout,nil)
        let fm = FileManager.default
        let cwd = URL(fileURLWithPath:fm.currentDirectoryPath)
        let contents = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("Contents")
        let home = cwd.appendingPathComponent("build/New User "+UUID().uuidString)
        try fm.createDirectory(at:home,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:home) }
        let plan = InstallPlan(payload:contents.appendingPathComponent("Helpers/Passage.app"),
                               resources:contents.appendingPathComponent("Resources"),home:home)
        // A redirect can be larger than a small metadata file. Only the transport
        // gets headroom. An oversized or corrupt final file must never pass.
        let metadata = try KokoroAssets.read(plan.resources).files.first { $0.size == 243 }!
        precondition(Installation.transferLimit(metadata.size) > 1143)
        precondition(Installation.transferLimit(metadata.size) <= metadata.size + 65536)
        for size in [metadata.size-1, metadata.size, metadata.size+1] {
            let bad = Data(repeating:0,count:size)
            do {
                _ = try metadata.decode(bad)
                fatalError("Invalid Kokoro data accepted")
            } catch is InstallFailure {}
            let mlx = WeightManifest.Weight(path:"probe",digest:metadata.digest,size:metadata.size)
            let probe = home.appendingPathComponent("probe")
            try bad.write(to:probe)
            let valid = try mlx.verified(probe,check:{})
            precondition(!valid)
        }
        print("PASS redirect allowance and strict Kokoro/MLX payload checks")
        let wizard = Wizard(plan:plan)
        precondition(wizard.selected == ["qwen"] && Installation(plan).selected == wizard.selected)
        print("PASS Qwen alone preselected")
        // This offline fixture supplies Kokoro, exercising the Python-free path.
        let app = NSApplication.shared
        app.applicationIconImage = NSImage(contentsOf:plan.resources.appendingPathComponent("Passage.icns"))
        let host = NSHostingView(rootView:InstallerView(wizard:wizard))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:730,height:600),styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView = host
        window.orderBack(nil)
        @MainActor func snap(_ name:String) async throws {
            try await Task.sleep(nanoseconds:250_000_000)
            host.layoutSubtreeIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:cwd.appendingPathComponent("build/wizard-"+name+".png"))
        }
        @MainActor func finish() async throws {
            for _ in 0..<18000 {
                if wizard.page != .working { break }
                try await Task.sleep(nanoseconds:200_000_000)
            }
            print(wizard.status)
            guard wizard.page == .complete else { throw InstallFailure("Setup did not finish") }
        }
        await wizard.inspect()
        if wizard.inspectionError == nil {
            precondition((wizard.needed ?? 0) > 3_000_000_000 && wizard.canInstall)
        } else {
            precondition(!wizard.canInstall)
        }
        try await snap("qwen")
        wizard.selected.insert("breeze")
        precondition(wizard.needsReview && !wizard.canInstall)
        wizard.selected = ["kokoro"]
        precondition(!wizard.needsReview)
        await wizard.inspect()
        precondition((wizard.needed ?? 0) > 160_000_000 && !plan.hasApp && !plan.hasRuntime)
        try await snap("welcome")
        let cancelled = Installation(plan)
        cancelled.cancel()
        do { try cancelled.install(allowDownload:false); fatalError() }
        catch is CancellationError {}
        do { try Installation(plan,selected:wizard.selected).install(allowDownload:false); fatalError() }
        catch let failure as InstallFailure { precondition(failure.message.contains("download")) }
        precondition(!plan.hasApp)
        print("PASS cancelled and unapproved fresh installs")
        if !CommandLine.arguments.contains("--approved-network-test") {
            try fm.createDirectory(at:plan.cache.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:URL(fileURLWithPath:CommandLine.arguments[2]),to:plan.cache)
            await wizard.inspect()
            precondition(wizard.needed == 0)
        }
        wizard.advance()
        try await snap("progress")
        try await finish()
        precondition(plan.hasApp && plan.hasRuntime)
        try await snap("ready")
        print("PASS first install and real two-voice test")
        let probe = Process()
        probe.executableURL = plan.destination.appendingPathComponent("Contents/MacOS/Passage")
        probe.environment = ["HOME":home.path,"PASSAGE_CHECK_RUNTIME":plan.runtime.path,"PATH":"/usr/bin:/bin"]
        probe.arguments = ["--check-voice","--speech-backend","kokoro"]
        try probe.run()
        probe.waitUntilExit()
        precondition(probe.terminationStatus == 0)
        print("PASS installed executable launches and plays both voices")
        let abort = Installation(plan,selected:wizard.selected)
        abort.progress = { [weak abort] fraction,_ in if fraction >= 0.15 { abort?.cancel() } }
        do { try abort.install(allowDownload:false); fatalError() }
        catch is CancellationError {}
        precondition(plan.hasApp && plan.hasRuntime)
        print("PASS cancellation preserves existing app and voices")
        wizard.page = .welcome
        await wizard.inspect()
        precondition(wizard.needed == 0)
        wizard.advance()
        try await finish()
        print("PASS offline reuse and duplicate install")
        let resource = plan.destination.appendingPathComponent("Contents/Resources/dialogue.txt")
        try Data("unrelated".utf8).write(to:resource)
        do { try Installation(plan,selected:wizard.selected).install(allowDownload:false); fatalError() }
        catch let failure as InstallFailure { print("PASS invalid destination refused",failure.message.prefix(50)) }
        let after = try String(contentsOf:resource,encoding:.utf8)
        precondition(after == "unrelated")
        window.orderOut(nil)
    }
}
