import AppKit

/// Muestra la carpeta extraída en Explorer si está instalado; si no, en Finder.
@MainActor
enum FileViewer {
    private static var explorer: URL? {
        let installed = URL(fileURLWithPath: "/Applications/Explorer.app")
        let id = "com.miguelrodriguez.NuFinder"
        if Bundle(url: installed)?.bundleIdentifier == id { return installed }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }

    static var name: String { explorer == nil ? "Finder" : "Explorer" }

    static func show(_ folder: URL) {
        guard let explorer else { return showInFinder(folder) }
        NSWorkspace.shared.open([folder], withApplicationAt: explorer, configuration: .init()) { _, error in
            if error != nil { Task { @MainActor in showInFinder(folder) } }
        }
    }

    private static func showInFinder(_ folder: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}
