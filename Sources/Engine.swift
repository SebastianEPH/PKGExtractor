import Foundation

struct PkgFile: Decodable {
    let path: String
    let size: Int64
}

struct PkgInfo: Decodable {
    let contentId: String
    let titleId: String
    let sfo: [String: String]
    let icon: Data?
    let files: [PkgFile]
    let warning: String?

    var title: String { sfo["TITLE"] ?? titleId }
    var version: String { sfo["APP_VER"] ?? sfo["VERSION"] ?? "—" }
    var totalSize: Int64 { files.reduce(0) { $0 + $1.size } }
    var kind: String {
        let category = sfo["CATEGORY"] ?? ""
        if category == "ac" { return "DLC" }
        if category == "gp" { return "Actualización" }
        return category.hasPrefix("gd") ? "Juego / app" : "PKG"
    }
}

struct Progress: Decodable {
    let done: Int64?
    let total: Int64?
    let finished: Bool?
    let error: String?
}

struct EngineError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Ejecuta el binario `pkg-engine` incluido dentro de la app.
enum Engine {
    static func process(_ arguments: [String]) -> (Process, Pipe) {
        let process = Process()
        process.executableURL = Bundle.main.url(forAuxiliaryExecutable: "pkg-engine")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        return (process, pipe)
    }

    static func inspect(_ url: URL) async throws -> PkgInfo {
        try await Task.detached {
            let (process, pipe) = process(["inspect", url.path])
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            if let info = try? JSONDecoder().decode(PkgInfo.self, from: data) { return info }
            let failure = try? JSONDecoder().decode(Progress.self, from: data)
            throw EngineError(message: failure?.error ?? "No se pudo leer el PKG.")
        }.value
    }

    /// Lanza la extracción ya iniciada en `process` y avisa del progreso línea a línea.
    static func extract(_ process: Process, _ pipe: Pipe,
                        onProgress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        try process.run()
        var finished = false
        var failure: String?
        for try await line in pipe.fileHandleForReading.bytes.lines {
            guard let step = try? JSONDecoder().decode(Progress.self, from: Data(line.utf8)) else { continue }
            if let error = step.error { failure = error }
            if step.finished == true { finished = true }
            if let done = step.done, let total = step.total { onProgress(done, total) }
        }
        process.waitUntilExit()
        if !finished { throw EngineError(message: failure ?? "La extracción se interrumpió.") }
    }
}
