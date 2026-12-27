import SwiftUI

@MainActor final class Wizard: ObservableObject {
    enum Page { case welcome, working, complete, failure }
    @Published var page:Page = .welcome
    @Published var status = ""
    @Published var fraction = 0.0
    @Published var cancelling = false
    @Published var needed:Int?
    @Published var selected = SpeechChoice.initial {
        didSet {
            guard selected != oldValue else { return }
            needed = nil
            inspectionError = nil
            accepted = false
        }
    }
    @Published var inspectionError:String?
    @Published var accepted = false
    var needsReview:Bool { !selected.isDisjoint(with:["fish","breeze"]) }
    var canInstall:Bool {
        page == .welcome && !selected.isEmpty && needed != nil && (!needsReview || accepted)
    }
    let plan:InstallPlan
    private var job:Installation?
    private var activity:NSObjectProtocol?
    var quitAfterCancellation = false
    init(plan:InstallPlan) { self.plan = plan }
    func inspect() async {
        let target = plan, ids = selected
        needed = nil
        inspectionError = nil
        guard !ids.isEmpty else { return }
        do {
            let bytes = try await Task.detached(priority:.userInitiated) {
                try Installation(target, selected:ids).neededBytes()
            }.value
            guard !Task.isCancelled, ids == selected else { return }
            needed = bytes
        } catch {
            guard !Task.isCancelled, ids == selected else { return }
            inspectionError = error.localizedDescription
        }
    }
    func advance() {
        guard canInstall, let needed else { return }
        start(approved:needed > 0)
    }
    private func start(approved:Bool) {
        guard job == nil else { return }
        let current = Installation(plan,selected:selected)
        job = current
        page = .working
        status = "Preparing Passage"
        fraction = 0
        cancelling = false
        activity = ProcessInfo.processInfo.beginActivity(options:[.userInitiated,.suddenTerminationDisabled],reason:"Installing Passage")
        current.progress = { [weak self] progress,label in
            DispatchQueue.main.async {
                guard let self, self.page == .working, !self.cancelling else { return }
                self.fraction = max(self.fraction,progress)
                self.status = label
            }
        }
        Task {
            let result = await Task.detached(priority:.userInitiated) {
                Result { try current.install(allowDownload:approved) }
            }.value
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
            job = nil
            if quitAfterCancellation {
                NSApp.reply(toApplicationShouldTerminate:true)
                return
            }
            switch result {
            case .success: page = .complete
            case .failure(let error) where error is CancellationError: page = .welcome; await inspect()
            case .failure(let error): status = error.localizedDescription; page = .failure
            }
        }
    }
    func cancel() {
        cancelling = true
        status = "Stopping setup…"
        job?.cancel()
    }
    func launch() {
        NSWorkspace.shared.openApplication(at:plan.destination,configuration:.init()) { _,error in
            DispatchQueue.main.async {
                if let error { self.status = error.localizedDescription; self.page = .failure }
                else { NSApp.terminate(nil) }
            }
        }
    }
}

struct InstallerView:View {
    @ObservedObject var wizard:Wizard
    @State private var showSpeechDetails = false
    private var title:String {
        switch wizard.page {
        case .welcome: return "Welcome to Passage"
        case .working: return "Installing Passage"
        case .complete: return "Ready to read"
        case .failure: return "Setup needs attention"
        }
    }
    private var subtitle:String {
        switch wizard.page {
        case .welcome: return "Choose one or more speech models for offline narration."
        case .working: return "Keep this window open until setup finishes."
        case .complete: return "Open a book and press ⌘R to start listening."
        case .failure: return "Setup stopped before opening Passage."
        }
    }
    @ViewBuilder private func row(_ icon:String,_ title:String,_ detail:String) -> some View {
        HStack(alignment:.top,spacing:14) {
            Image(systemName:icon).font(.system(size:19,weight:.medium)).foregroundStyle(.indigo).frame(width:26,height:22)
            VStack(alignment:.leading,spacing:4) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
        }
    }
    private var choices:some View {
        VStack(alignment:.leading,spacing:12) {
            ForEach(SpeechChoice.all,id:\.id) { choice in
                Toggle(isOn:Binding(get:{ wizard.selected.contains(choice.id) },set:{ enabled in
                    if enabled { wizard.selected.insert(choice.id) }
                    else { wizard.selected.remove(choice.id) }
                })) {
                    VStack(alignment:.leading,spacing:2) {
                        HStack {
                            Text(choice.title).fontWeight(.semibold)
                            Spacer()
                            Text(choice.sizeLabel).monospacedDigit().foregroundStyle(.secondary)
                        }
                        Text(choice.detail).font(.callout).foregroundStyle(.secondary)
                    }
                }.toggleStyle(.checkbox)
            }
            Divider()
            if !wizard.selected.subtracting(["kokoro"]).isEmpty {
                Text("Uses the existing Passage runtime or requires native Python 3.12. Setup gets missing model files from Hugging Face and shared MLX Audio packages from PyPI.")
            }
            if wizard.selected.contains("fish") {
                Text("Built with Fish Audio · [Fish Audio Community License](https://huggingface.co/fishaudio/drama-3/blob/main/LICENSE)")
            }
            if wizard.selected.contains("breeze") {
                Text("[Breeze license](https://huggingface.co/BreezeBlue/Breeze-TTS-2/blob/main/LICENSE) · Research and noncommercial use only, including generated audio.")
            }
            if wizard.needsReview {
                Toggle("I have reviewed and accept the selected model licenses.",isOn:$wizard.accepted)
                    .toggleStyle(.checkbox)
            }
            Button("About speech models…") { showSpeechDetails = true }.buttonStyle(.link)
        }.font(.callout).frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private var downloadSummary:some View {
        if wizard.selected.isEmpty {
            Text("Select at least one speech model.").foregroundStyle(.secondary)
        } else if let error = wizard.inspectionError {
            Text(error).foregroundStyle(.red).textSelection(.enabled)
        } else if let bytes = wizard.needed {
            if bytes == 1 && wizard.selected != ["kokoro"] {
                Text("Download shared MLX packages from PyPI. Model files are local.").fontWeight(.medium)
            } else if bytes > 0 {
                let size = ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file)
                Text(wizard.selected == ["kokoro"] ? "Download \(size) from Hugging Face." : "Download \(size) of models, plus shared MLX packages from PyPI if missing.")
                    .fontWeight(.medium)
            } else {
                Text("All required files are local. No download needed.")
            }
        } else {
            HStack { ProgressView().controlSize(.small); Text("Checking local files…") }
        }
    }
    var body:some View {
        HStack(spacing:0) {
            VStack(spacing:14) {
                Image(nsImage:NSApplication.shared.applicationIconImage).resizable().frame(width:126,height:126)
                Text("Passage").font(.system(size:27,weight:.medium,design:.serif)).foregroundStyle(.white)
                Text("MAC  •  " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                    .font(.caption.weight(.medium)).tracking(1.6).foregroundStyle(.white.opacity(0.68))
            }.frame(width:194).frame(maxHeight:.infinity)
             .background(LinearGradient(colors:[Color(red:0.19,green:0.25,blue:0.46),Color(red:0.06,green:0.08,blue:0.16)],startPoint:.topLeading,endPoint:.bottomTrailing))
            VStack(alignment:.leading,spacing:16) {
                Text(title).font(.system(size:25,weight:.semibold))
                Text(subtitle).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                Divider()
                switch wizard.page {
                case .welcome:
                    ScrollView {
                        choices.padding(.trailing,8).padding(.vertical,2)
                    }
                    downloadSummary.fixedSize(horizontal:false,vertical:true)
                    Text("Install to ~/Applications/Passage.app").font(.callout).foregroundStyle(.secondary)
                case .working:
                    ProgressView(value:wizard.fraction).tint(.indigo)
                    Text(wizard.status).fontWeight(.medium)
                    Text("Progress shows setup steps. Large downloads may take several minutes.").font(.callout).foregroundStyle(.secondary)
                case .complete:
                    row("checkmark.circle.fill","Passage is ready","Switch models in Settings → Speech. Passage assigns voices automatically. Change a character’s voice in Settings → Voices.")
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([wizard.plan.destination]) }
                case .failure:
                    ScrollView { Text(wizard.status).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                }
                Spacer(minLength:0)
                HStack {
                    switch wizard.page {
                    case .welcome:
                        Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button((wizard.needed ?? 0) > 0 ? "Download & Install" : "Install Passage") { wizard.advance() }
                            .disabled(!wizard.canInstall).buttonStyle(.borderedProminent)
                    case .working:
                        Spacer()
                        Button("Cancel installation") { wizard.cancel() }.disabled(wizard.cancelling)
                    case .complete:
                        Button("Done") { NSApp.terminate(nil) }
                        Spacer()
                        Button("Open Passage") { wizard.launch() }.keyboardShortcut(.defaultAction)
                    case .failure:
                        Button("Quit") { NSApp.terminate(nil) }
                        Spacer()
                        Button("Back to setup") { wizard.page = .welcome; Task { await wizard.inspect() } }.keyboardShortcut(.defaultAction)
                    }
                }.controlSize(.large)
            }.padding(30).frame(width:536).background(Color(nsColor:.windowBackgroundColor))
        }.frame(width:730,height:600)
        .sheet(isPresented:$showSpeechDetails) {
            VStack(alignment:.leading,spacing:16) {
                Text("Speech on this Mac").font(.title2.weight(.semibold))
                row("waveform","Offline narration","Qwen is preselected. Choose additional models or switch to Kokoro for a smaller download without Python. Books and audio stay on your Mac.")
                row("text.bubble","Automatic casting and expression","On macOS 26 or later, Apple’s on-device language model can help identify speakers and tone when available. It only analyzes text. Your chosen speech model does the talking.")
                Divider()
                Text("Other speech models").font(.headline)
                Text("Qwen, Breeze and Fish share one MLX Audio environment. Model sizes exclude that environment. If Passage has no runtime yet, you need native Python 3.12. Setup downloads missing packages only with your approval.")
                Text("In Settings → Speech you can switch models or point Passage to existing local files. Change any character’s voice in Settings → Voices.")
                HStack {
                    Spacer()
                    Button("Done") { showSpeechDetails = false }.keyboardShortcut(.defaultAction)
                }
            }.padding(26).frame(width:480).fixedSize(horizontal:false,vertical:true)
        }
    }
}

#if !INSTALLER_CHECK
@MainActor final class InstallerDelegate:NSObject, NSApplicationDelegate {
    weak var wizard:Wizard?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        guard let wizard, wizard.page == .working else { return .terminateNow }
        wizard.quitAfterCancellation = true
        wizard.cancel()
        return .terminateLater
    }
}

@main struct PassageInstaller:App {
    @NSApplicationDelegateAdaptor(InstallerDelegate.self) private var delegate
    @StateObject private var wizard = Wizard(plan:.current())
    var body:some Scene {
        Window("Install Passage",id:"install") {
            InstallerView(wizard:wizard)
                .task(id:wizard.selected) { await wizard.inspect() }
                .onAppear { delegate.wizard = wizard; NSApp.activate(ignoringOtherApps:true) }
                .onDisappear { if wizard.page == .working { wizard.cancel() } }
        }.windowResizability(.contentSize)
    }
}
#endif
