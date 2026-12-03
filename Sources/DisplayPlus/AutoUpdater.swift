import AppKit
import Foundation

/// Busca, descarga e instala actualizaciones desde GitHub Releases.
@MainActor
final class AutoUpdater: ObservableObject {
    static let shared = AutoUpdater()

    private let repoOwner = "Jordigb44"
    private let repoName = "DisplayPlus"

    private let apiURL = URL(string: "https://api.github.com/repos/Jordigb44/DisplayPlus/releases/latest")!

    @Published var isChecking = false
    @Published var updateAvailable = false
    @Published var latestVersion: String?
    @Published var releaseNotes: String?
    @Published var downloadURL: URL?
    @Published var isDownloading = false
    @Published var downloadProgress: Double = 0
    @Published var statusMessage = ""

    private var downloadTask: Task<Void, Never>?

    private init() {}

    /// Versión actual del bundle (ej. "1.1.3").
    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    /// Versión con prefijo "v" para comparar con los tags de GitHub.
    var currentTag: String { "v\(currentVersion)" }

    /// Comprueba si hay una nueva versión disponible.
    func checkForUpdates(force: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        statusMessage = "Buscando actualizaciones…"

        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Display+ Updater", forHTTPHeaderField: "User-Agent")

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)

            let latestTag = release.tag_name

            if latestTag.compare(currentTag, options: .numeric) == .orderedDescending {
                await MainActor.run {
                    self.updateAvailable = true
                    self.latestVersion = latestTag
                    self.releaseNotes = release.body
                    self.downloadURL = release.assets.first { $0.name.hasSuffix(".dmg") }?.browser_download_url
                    self.statusMessage = "Versión \(latestTag) disponible"
                }
            } else {
                await MainActor.run {
                    self.updateAvailable = false
                    self.statusMessage = "Ya tienes la versión más reciente (\(currentTag))"
                }
            }
        } catch {
            await MainActor.run {
                self.statusMessage = "Error al comprobar actualizaciones: \(error.localizedDescription)"
            }
        }

        isChecking = false
    }

    /// Descarga el DMG, lo monta, copia la app a /Applications y relanza.
    func installUpdate() {
        guard let url = downloadURL, !isDownloading else { return }

        downloadTask = Task {
            await downloadAndInstall(url: url)
        }
    }

    private func downloadAndInstall(url: URL) async {
        isDownloading = true
        downloadProgress = 0
        statusMessage = "Descargando actualización…"

        do {
            let tempDir = FileManager.default.temporaryDirectory
            let dmgURL = tempDir.appendingPathComponent("DisplayPlus.dmg")

            // Descargar
            let (downloadURL, response) = try await URLSession.shared.download(from: url)

            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }

            try FileManager.default.moveItem(at: downloadURL, to: dmgURL)

            // Montar el DMG
            statusMessage = "Instalando actualización…"
            try await runProcess("/usr/bin/hdiutil", arguments: ["attach", "-nobrowse", "-noverify", "-noautoopen", dmgURL.path])

            // Buscar el .app en /Volumes
            let volumes = try FileManager.default.contentsOfDirectory(atPath: "/Volumes")
            guard let volumeName = volumes.first(where: { $0.hasPrefix("Display+") }) else {
                throw NSError(domain: "AutoUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "No se encontró el volumen de Display+"])
            }

            let volumeURL = URL(fileURLWithPath: "/Volumes/\(volumeName)")
            let appURL = volumeURL.appendingPathComponent("Display+.app")

            guard FileManager.default.fileExists(atPath: appURL.path) else {
                throw NSError(domain: "AutoUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "No se encontró Display+.app en el volumen"])
            }

            // Copiar a /Applications (sobrescribir si existe)
            let targetURL = URL(fileURLWithPath: "/Applications/Display+.app")
            if FileManager.default.fileExists(atPath: targetURL.path) {
                try FileManager.default.removeItem(at: targetURL)
            }
            try FileManager.default.copyItem(at: appURL, to: targetURL)

            // Desmontar el DMG
            try await runProcess("/usr/bin/hdiutil", arguments: ["detach", volumeURL.path, "-quiet"])

            // Eliminar el DMG temporal
            try? FileManager.default.removeItem(at: dmgURL)

            // Lanzar la nueva versión y terminar la actual
            await MainActor.run {
                self.statusMessage = "Actualización instalada. Reiniciando Display+…"
            }

            let newApp = URL(fileURLWithPath: "/Applications/Display+.app")
            let workspace = NSWorkspace.shared
            workspace.open(newApp)

            NSApp.terminate(nil)

        } catch {
            await MainActor.run {
                self.statusMessage = "Error al instalar: \(error.localizedDescription)"
                self.isDownloading = false
            }
        }
    }

    private func runProcess(_ path: String, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            process.terminationHandler = { process in
                if process.terminationStatus == 0 {
                    continuation.resume(returning: ())
                } else {
                    let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                    let errorMsg = String(data: errorData, encoding: .utf8) ?? "Error desconocido"
                    continuation.resume(throwing: NSError(domain: "AutoUpdater", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errorMsg]))
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        isDownloading = false
        downloadProgress = 0
        statusMessage = "Descarga cancelada"
    }
}

// MARK: - Modelos GitHub

private struct GitHubRelease: Codable {
    let tag_name: String
    let body: String?
    let assets: [GitHubReleaseAsset]
}

private struct GitHubReleaseAsset: Codable {
    let name: String
    let browser_download_url: URL
}
