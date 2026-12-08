import SwiftUI
import Security
import NimbleViews
import UniformTypeIdentifiers

struct StudioIdentities: View {
    static let altInfo = "AltStore Classic uses its own Apple signing identity and profile. Keep AltServer connected and approve the install in AltStore."
    static let localInfo = "Creates an ad hoc signature for export. To install on a standard iPhone, choose an Apple signing identity or re-sign the export in AltStore."
    var onSelect: (() -> Void)? = nil
    @AppStorage("dsign.identity") private var selected = "altstore"
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]) var keys: FetchedResults<CertificatePair>
    @State private var directory: URL?
    @State private var bundles: [IdentityBundle] = []
    @State private var pickingFolder = false
    @State private var pending: IdentityBundle?
    @State private var password = ""
    @State private var busy = false
    @State private var error = ""
    @State private var addingPaid = false
    @State private var browsingNex = false
    @State private var currentEntries: [NexCatalog.Entry] = []
    @State private var fetchingEntries = false
    @State private var catalogIssue = ""

    static func name(_ id: String, keys: [CertificatePair]) -> String {
        if id == "altstore" { return "My AltStore identity" }
        if id == "local" { return "Local ad hoc" }
        if id == "nex" { return "Newest Nex match" }
        guard let key = keys.first(where: { $0.uuid == id }) else { return "Choose an identity" }
        return key.nickname ?? Storage.shared.getProvisionFileDecoded(for: key)?.Name ?? "Personal certificate"
    }

    var body: some View {
        StudioPage(title: "Identities") {
            choice("My AltStore identity", Self.altInfo, "altstore")
            choice("Local ad hoc", Self.localInfo, "local")
            choice("Newest Nex match", "Select the newest active Nex listing that matches an available signing identity.", "nex")
                .disabled(!keys.contains(where: { !$0.revoked && ($0.expiration ?? .distantPast) > Date() }))
            ForEach(keys, id: \.objectID) { key in
                if let id = key.uuid {
                    choice(Self.name(id, keys: [key]), key.revoked ? "Revoked" : "Expires \(key.expiration?.formatted(date: .abbreviated, time: .omitted) ?? "—")", id)
                        .disabled(key.revoked || (key.expiration ?? .distantPast) <= Date())
                }
            }
            DisclosureGroup("Nex certificate catalog", isExpanded: $browsingNex) {
                VStack(alignment: .leading, spacing: 13) {
                    if fetchingEntries { ProgressView("Checking Nex…") }
                    else if !catalogIssue.isEmpty { Text(catalogIssue).font(.footnote) }
                    else if currentEntries.isEmpty { Text("No current certificates listed.").font(.footnote) }
                    ForEach(currentEntries) { entry in
                        Button {
                            Task { await selectNex(entry) }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(entry.name)
                                Text("Listed through " + entry.valid_to).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Button("Refresh catalog") { Task { await refreshNex() } }.disabled(fetchingEntries)
                }.padding(.vertical, 8)
            }.task(id: browsingNex) { if browsingNex { await refreshNex() } }
            Text("Certificate folder").font(.title2.bold())
            Text("Connect a folder once, then choose a certificate by name. Keep each .p12 and its matching .mobileprovision together in a subfolder.").font(.subheadline).foregroundStyle(.secondary)
            Button { pickingFolder = true } label: { Label(directory?.lastPathComponent ?? "Connect folder", systemImage: "folder.badge.plus") }
            ForEach(bundles) { bundle in
                Button { password = ""; pending = bundle } label: {
                    HStack { Label(bundle.name, systemImage: "person.badge.key"); Spacer(); Text("Select") }
                }.buttonStyle(.bordered)
            }
            if directory != nil && bundles.isEmpty {
                Text("No certificate pairs found in this folder.").font(.footnote).foregroundStyle(.secondary)
            }
            Button("Add personal or paid certificate from files") { addingPaid = true }
            if busy { ProgressView("Preparing identity…") }
        }.disabled(busy)
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            do {
                let url = try result.get()
                try connect(url)
            } catch { self.error = error.localizedDescription }
        }
        .task {
            guard let data = UserDefaults.standard.data(forKey: "dsign.identityFolder") else { return }
            do {
                var stale = false
                let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
                try connect(url)
            } catch { self.error = "Reconnect the certificate folder in Files." }
        }
        .sheet(item: $pending) { bundle in
            StudioPage(title: "Use identity") {
                Text(bundle.name).font(.title3.bold())
                SecureField("Certificate password, if set", text: $password)
                    .textFieldStyle(.roundedBorder)
                Button("Use certificate") {
                    let pass = password
                    password = ""
                    pending = nil
                    Task { await activate(bundle, password: pass) }
                }.buttonStyle(.borderedProminent).tint(StudioStyle.panel)
                Button("Cancel") { pending = nil; password = "" }
            }.presentationDetents([.medium])
        }
        .sheet(isPresented: $addingPaid) {
            FileImporterRepresentableView(allowedContentTypes: [.p12, .mobileProvision], allowsMultipleSelection: true) { files in
                addingPaid = false
                guard files.count == 2, let key = files.first(where: { $0.pathExtension.lowercased() == "p12" }),
                      let profile = files.first(where: { $0.pathExtension.lowercased() == "mobileprovision" }) else {
                    error = "Select both your .p12 and matching .mobileprovision in Files."
                    return
                }
                password = ""
                pending = IdentityBundle(name: key.deletingPathExtension().lastPathComponent, key: key, profile: profile)
            }
        }
        .studioError($error)
    }

    @MainActor private func refreshNex() async {
        fetchingEntries = true
        defer { fetchingEntries = false }
        do {
            currentEntries = try await NexCatalog.currentEntries()
            catalogIssue = ""
        } catch {
            currentEntries = []
            catalogIssue = "Nex is unavailable. " + error.localizedDescription
        }
    }

    @MainActor private func selectNex(_ entry: NexCatalog.Entry) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            guard let id = try await NexCatalog.match(entry, profiles: NexCatalog.profiles(from: Array(keys))) else {
                error = "This listing has no matching signing identity on this device. Choose My AltStore identity to sign with your account."
                return
            }
            selected = id
            onSelect?()
        } catch { self.error = error.localizedDescription }
    }

    private func choice(_ title: String, _ detail: String, _ id: String) -> some View {
        Button {
            selected = id
            onSelect?()
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: selected == id ? "checkmark.circle.fill" : "circle").foregroundStyle(StudioStyle.lime)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding().background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain).accessibilityValue(selected == id ? "Selected" : "")
    }

    private func connect(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let discovered = try IdentityBundle.scan(url)
        let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: "dsign.identityFolder")
        directory = url
        bundles = discovered
    }

    @MainActor private func activate(_ bundle: IdentityBundle, password: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let scoped = directory?.startAccessingSecurityScopedResource() == true
        defer { if scoped { directory?.stopAccessingSecurityScopedResource() } }
        do {
            let keyData = try Data(contentsOf: bundle.key)
            let profileData = try Data(contentsOf: bundle.profile)
            try bundle.validate(keyData, password: password)
            if let existing = keys.first(where: { cert in
                guard !cert.revoked, let p = Storage.shared.getFile(.provision, from: cert),
                      let k = Storage.shared.getFile(.certificate, from: cert) else { return false }
                return (try? Data(contentsOf: p)) == profileData && (try? Data(contentsOf: k)) == keyData
            }), let id = existing.uuid {
                selected = id
            } else {
                let handler = CertificateFileHandler(key: bundle.key, provision: bundle.profile, password: password, nickname: bundle.name)
                try await handler.copy()
                try await handler.addToDatabase()
                selected = handler.identityID
            }
            onSelect?()
        } catch { self.error = error.localizedDescription }
    }
}

private struct IdentityBundle: Identifiable {
    var id: URL { key }
    let name: String
    let key: URL
    let profile: URL

    static func scan(_ root: URL) throws -> [Self] {
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
        let folders = children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        return try ([root] + folders).compactMap { folder in
            let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            let keys = files.filter { $0.pathExtension.lowercased() == "p12" }
            let profiles = files.filter { $0.pathExtension.lowercased() == "mobileprovision" }
            guard keys.count == 1, profiles.count == 1 else { return nil }
            return Self(name: folder.lastPathComponent, key: keys[0], profile: profiles[0])
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func validate(_ data: Data, password: String) throws {
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, [kSecImportExportPassphrase as String: password] as CFDictionary, &items)
        guard status == errSecSuccess, let rows = items as? [[String: Any]],
              let raw = rows.first?[kSecImportItemIdentity as String] else {
            throw NSError(domain: "DSign", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not unlock this certificate. Check its password."])
        }
        let identity = raw as! SecIdentity
        var certificate: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate,
              let profile = CertificateReader(profile).decoded, profile.ExpirationDate > Date(),
              profile.DeveloperCertificates?.contains(SecCertificateCopyData(certificate) as Data) == true else {
            throw NSError(domain: "DSign", code: 2, userInfo: [NSLocalizedDescriptionKey: "The provisioning profile must be current and include this signing certificate."])
        }
    }
}
