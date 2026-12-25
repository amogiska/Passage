import SwiftUI

struct SpeechSettings:View {
    @ObservedObject var session:Session
    @State private var warning:String?
    @State private var pending:URL?
    @State private var confirming = false
    private var pythonReady:Bool { MLXBackend.supports(MLXBackend.python) }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Text("Narration").font(.headline)
                Text("Choose one local voice engine. Switching stops playback and keeps each character’s place in the cast.")
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                ForEach(VoiceRuntime.registered,id:\.id) { engine in
                    Divider()
                    let mlx = engine as? MLXBackend
                    let folder = VoiceRuntime.folder(engine)
                    let found = mlx?.matches(folder) ?? engine.ready(at:folder)
                    let active = session.backend.id == engine.id
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(engine.title).fontWeight(.semibold)
                            Text(mlx?.summary ?? "Fast default · Installed by Passage · 166 MB")
                            if let mlx { Text(mlx.notice).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if found && (mlx == nil || MLXBackend.supports(MLXBackend.python,type:mlx?.modelType)) {
                            if active && session.voiceReady {
                                Label("Selected",systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                            } else {
                                Button("Use") { session.use(engine) }.accessibilityLabel("Use " + engine.title)
                            }
                        } else {
                            Text(found ? "Needs MLX" : "Not found").foregroundStyle(.secondary)
                        }
                    }
                    if let mlx {
                        HStack {
                            Button("Locate model…") { pick(mlx) }.help(folder.path)
                            Link("Download & license ↗",destination:mlx.source)
                                .help("Open the model page in your browser. No automatic downloads.")
                            if found { Text("Files found").foregroundStyle(.secondary) }
                        }.controlSize(.small)
                    }
                }
                Divider()
                HStack {
                    Text("Optional MLX Audio environment").fontWeight(.medium)
                    Spacer()
                    Button(pythonReady ? "Change folder…" : "Locate folder…") { pick(nil) }
                        .help(MLXBackend.python.path)
                }
                Text("Qwen, Fish and Breeze use a trusted local Python environment with mlx-audio (tested with 0.6.13). Download links open your browser. Passage never installs these extras.")
                Text(Advisor.available ? "On-device text model available for speaker and tone recognition." : "On-device text model unavailable. Using local speaker and tone rules.")
                    .foregroundStyle(.secondary)
            }.padding(18).font(.callout).frame(maxWidth:.infinity,alignment:.leading)
        }
        .alert("Check folder",isPresented:Binding(get:{warning != nil},set:{_ in warning = nil})) {
            Button("OK") { warning = nil }
        } message: { Text(warning ?? "") }
        .alert("Trust this Python environment?",isPresented:$confirming) {
            Button("Cancel",role:.cancel) { pending = nil }
            Button("Trust and use") { if let pending { save(pending,key:"venv") } }
        } message: { Text("Passage will run code from this folder with access to the text you play. Only use a trusted environment.\n" + (pending?.path ?? "")) }
    }
    private func save(_ url:URL,key:String) {
        UserDefaults.standard.set(url.path,forKey:"local."+key)
        session.use(session.backend,remember:false)
    }
    private func pick(_ model:MLXBackend?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = model.map { "Choose the \($0.title) folder containing config.json." } ??
            "Choose a trusted MLX Audio environment containing bin/python."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let model {
            guard model.matches(url) else { warning = "This folder does not contain the expected \(model.title) files."; return }
            save(url,key:model.id)
        } else if MLXBackend.supports(url.appendingPathComponent("bin/python")) {
            pending = url
            confirming = true
        } else { warning = "Choose an MLX Audio environment containing bin/python and the mlx_audio package." }
    }
}
