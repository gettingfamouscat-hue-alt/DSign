import SwiftUI
import IDeviceSwift

struct StudioDelivery: View {
    enum Mode { case export, install, altstore }
    let app: AppInfoPresentable
    let mode: Mode
    @Environment(\.dismiss) private var dismiss
    @StateObject private var progress = InstallerStatusViewModel(isIdevice: false)
    @State private var package: URL?
    @State private var server: ServerInstaller?
    @State private var error = ""
    @State private var background: UIBackgroundTaskIdentifier = .invalid

    var body: some View {
        StudioPage(title: mode == .export ? "Export IPA" : "Install app") {
            Text(app.name ?? "App").font(.title2.bold())
            if let package {
                if mode != .export {
                    Button(mode == .altstore ? "Open AltStore Classic" : "Install on this device") {
                        Task { await send(package) }
                    }.buttonStyle(.borderedProminent).tint(StudioStyle.panel)
                    if server != nil { Text(progress.statusLabel).foregroundStyle(.secondary) }
                    if mode == .altstore { Text("AltStore signs the copy using your account. You can also save the IPA and select it under My Apps in AltStore.").font(.footnote).foregroundStyle(.secondary) }
                }
                ShareLink(item: package) { Label("Share or save IPA", systemImage: "square.and.arrow.up") }
            } else if error.isEmpty {
                ProgressView("Packaging your app…")
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            Button("Done") { dismiss() }
        }
        .task {
            do {
                let archive = ArchiveHandler(app: app, viewModel: progress)
                try await archive.move()
                let url = try await archive.archive()
                let safeName = (app.name ?? "DSign export").components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
                let target = url.deletingLastPathComponent().appendingPathComponent((safeName.isEmpty ? "App" : safeName) + ".ipa")
                if target != url { try FileManager.default.moveItem(at: url, to: target) }
                if Task.isCancelled { return }
                package = target
            } catch { self.error = error.localizedDescription }
        }
        .onDisappear { endHandoff(); server = nil }
    }

    @MainActor private func send(_ file: URL) async {
        do {
            error = ""
            let host = try server ?? ServerInstaller(app: app, viewModel: progress, loopbackOnly: mode == .altstore)
            host.packageUrl = file
            server = host
            var parts = URLComponents()
            parts.scheme = "altstore-classic"
            parts.host = "install"
            parts.queryItems = [URLQueryItem(name: "url", value: host.payloadEndpoint.absoluteString)]
            guard let url = mode == .altstore ? parts.url : URL(string: host.iTunesLink) else { throw URLError(.badURL) }
            endHandoff()
            background = UIApplication.shared.beginBackgroundTask(withName: "DSign IPA handoff") { endHandoff() }
            if await UIApplication.shared.open(url) {
                progress.status = .ready
            } else {
                endHandoff()
                error = mode == .altstore ? "AltStore Classic could not open. Install it first or save the IPA below." : "iOS could not start installation."
            }
        } catch { self.error = error.localizedDescription }
    }

    private func endHandoff() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }
}
