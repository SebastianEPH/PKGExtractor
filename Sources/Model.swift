import AppKit

/// Nodo del árbol de carpetas y archivos.
struct Node: Identifiable {
    let id: String
    let name: String
    var size: Int64
    var children: [Node]?

    static func tree(_ files: [PkgFile]) -> [Node] {
        build(files.map { ($0.path.split(separator: "/").map(String.init), $0.size) }, prefix: "")
    }

    private static func build(_ items: [([String], Int64)], prefix: String) -> [Node] {
        Dictionary(grouping: items, by: { $0.0[0] }).map { name, group in
            let path = prefix + name
            let nested = group.filter { $0.0.count > 1 }.map { (Array($0.0.dropFirst()), $0.1) }
            return Node(id: path, name: name, size: group.reduce(0) { $0 + $1.1 },
                        children: nested.isEmpty ? nil : build(nested, prefix: path + "/"))
        }
        .sorted {
            ($0.children != nil) != ($1.children != nil)
                ? $0.children != nil
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}

@MainActor
final class Model: ObservableObject {
    enum Phase: Equatable {
        case empty, loading, ready
        case extracting(done: Int64, total: Int64)
        case finished(URL)
    }

    @Published var phase = Phase.empty
    @Published var info: PkgInfo?
    @Published var nodes: [Node] = []
    @Published var error: String?

    private var source: URL?
    private var process: Process?
    private var cancelled = false

    var isExtracting: Bool {
        if case .extracting = phase { return true }
        return false
    }

    func open(_ url: URL) {
        guard !isExtracting, phase != .loading else { return }
        guard url.pathExtension.lowercased() == "pkg" else {
            error = "Solo se aceptan archivos .pkg de PS4."
            return
        }
        phase = .loading
        info = nil
        Task {
            do {
                let result = try await Engine.inspect(url)
                nodes = Node.tree(result.files)
                info = result
                source = url
                phase = .ready
            } catch {
                self.error = error.localizedDescription
                phase = .empty
            }
        }
    }

    func choosePkg() {
        let panel = NSOpenPanel()
        panel.message = "Elige un archivo .pkg de PS4"
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func chooseDestinationAndExtract() {
        guard let source, let info else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = source.deletingLastPathComponent()
        panel.prompt = "Extraer aquí"
        panel.message = "Se creará una carpeta nueva dentro de la que elijas"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        extract(source, info, into: parent)
    }

    func cancel() {
        cancelled = true
        process?.terminate()
    }

    private func extract(_ source: URL, _ info: PkgInfo, into parent: URL) {
        let fm = FileManager.default
        if let free = try? fm.attributesOfFileSystem(forPath: parent.path)[.systemFreeSize] as? Int64,
           free < info.totalSize {
            error = "No hay espacio: se necesitan \(bytes(info.totalSize)) y quedan \(bytes(free))."
            return
        }
        // Se extrae en una carpeta temporal propia: si falla o se cancela, no quedan restos a medias.
        let partial = parent.appendingPathComponent(".pkgextractor-\(UUID().uuidString)")
        let (process, pipe) = Engine.process(["extract", source.path, partial.path])
        self.process = process
        cancelled = false
        phase = .extracting(done: 0, total: info.totalSize)
        Task {
            do {
                try fm.createDirectory(at: partial, withIntermediateDirectories: false)
                try await Engine.extract(process, pipe) { done, total in
                    Task { @MainActor in
                        if self.isExtracting { self.phase = .extracting(done: done, total: total) }
                    }
                }
                let target = freeName(in: parent, for: info)
                try fm.moveItem(at: partial, to: target)
                phase = .finished(target)
            } catch {
                try? await Task.detached {
                    if fm.fileExists(atPath: partial.path) { try fm.removeItem(at: partial) }
                }.value
                if !cancelled { self.error = error.localizedDescription }
                phase = .ready
            }
            self.process = nil
        }
    }

    /// "CUSA00000 - Título (v01.00)", con un número al final si ya existe.
    private func freeName(in parent: URL, for info: PkgInfo) -> URL {
        let raw = "\(info.titleId) - \(info.title) (v\(info.version))"
        let base = String(raw.components(separatedBy: CharacterSet(charactersIn: "/:\\*?\"<>|\n\r"))
            .joined(separator: " ").prefix(120))
        var url = parent.appendingPathComponent(base)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = parent.appendingPathComponent("\(base) \(n)")
            n += 1
        }
        return url
    }
}

func bytes(_ value: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
}
