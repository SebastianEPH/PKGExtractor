import SwiftUI

@main
struct PKGExtractorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("PKG Extractor", id: "main") {
            ContentView(model: delegate.model)
                .frame(minWidth: 520, minHeight: 460)
        }
        .defaultSize(width: 620, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Abrir…") { delegate.model.choosePkg() }.keyboardShortcut("o")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { model.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isExtracting else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Hay una extracción en curso"
        alert.informativeText = "Cancélala antes de salir."
        alert.runModal()
        return .terminateCancel
    }
}

struct ContentView: View {
    @ObservedObject var model: Model
    @State private var targeted = false

    var body: some View {
        Group {
            if let info = model.info {
                detail(info)
            } else {
                dropZone
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.open(url)
            return true
        } isTargeted: { targeted = $0 }
        .alert("No se pudo completar", isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") {}
        } message: {
            Text(model.error ?? "")
        }
    }

    private var dropZone: some View {
        VStack(spacing: 14) {
            if model.phase == .loading {
                ProgressView("Leyendo el PKG…")
            } else {
                Image(systemName: "shippingbox").font(.system(size: 56)).foregroundStyle(.tint)
                Text("Arrastra aquí un archivo .pkg de PS4").font(.title2)
                Button("Elegir archivo…") { model.choosePkg() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(targeted ? Color.accentColor.opacity(0.12) : .clear)
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(targeted ? Color.accentColor : .secondary.opacity(0.4),
                              style: StrokeStyle(lineWidth: 2, dash: [8]))
        }
        .padding(20)
    }

    private func detail(_ info: PkgInfo) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if let data = info.icon, let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(width: 96, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(info.title).font(.title2.bold()).lineLimit(2)
                    Text("\(info.kind) · \(info.titleId) · v\(info.version)")
                    Text("\(info.files.count) archivos · \(bytes(info.totalSize))")
                    Text(info.contentId).font(.caption.monospaced()).textSelection(.enabled)
                }
                .foregroundStyle(.primary)
                Spacer()
            }
            .padding()

            if let warning = info.warning {
                Label(warning, systemImage: "lock.fill")
                    .font(.callout).foregroundStyle(.orange)
                    .padding([.horizontal, .bottom])
            }

            List(model.nodes, children: \.children) { node in
                HStack {
                    Image(systemName: node.children == nil ? "doc" : "folder.fill")
                        .foregroundStyle(node.children == nil ? Color.secondary : .accentColor)
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(bytes(node.size)).foregroundStyle(.secondary).monospacedDigit()
                }
            }

            footer(info).padding()
        }
    }

    @ViewBuilder
    private func footer(_ info: PkgInfo) -> some View {
        switch model.phase {
        case let .extracting(done, total):
            HStack(spacing: 12) {
                ProgressView(value: Double(done), total: Double(max(total, 1))) {
                    Text("Extrayendo… \(bytes(done)) de \(bytes(total))").monospacedDigit()
                }
                Button("Cancelar") { model.cancel() }
            }
        case let .finished(url):
            HStack {
                Label("Extraído", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button("Abrir otro…") { model.choosePkg() }
                Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .buttonStyle(.borderedProminent)
            }
        default:
            HStack {
                Button("Abrir otro…") { model.choosePkg() }
                Spacer()
                Text("Se extrae junto al .pkg").font(.callout).foregroundStyle(.secondary)
                Button("Extraer") { model.extract() }
                    .buttonStyle(.borderedProminent)
                    .disabled(info.warning != nil)
            }
        }
    }
}
