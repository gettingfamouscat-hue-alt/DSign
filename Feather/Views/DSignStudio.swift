import SwiftUI
import CoreData
import UniformTypeIdentifiers
import NimbleViews

enum StudioStyle {
    static let ink = Color(red: 0.062, green: 0.09, blue: 0.13)
    static let panel = Color(red: 0.105, green: 0.15, blue: 0.20)
    static let lime = Color(red: 0.80, green: 0.97, blue: 0.36)
}

struct StudioPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Image("DSignMark").resizable().frame(width: 30, height: 30)
                    Text("DSign").font(.headline)
                }
                Text(title).font(.system(size: 43, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                content()
            }.frame(maxWidth: 680, alignment: .leading).padding(22)
                .frame(maxWidth: .infinity)
        }.background(StudioStyle.ink.ignoresSafeArea())
    }
}

struct DSignStudio: View {
    var body: some View {
        TabView {
            StudioLibrary().tabItem { Label("Library", systemImage: "square.stack.3d.up") }
            StudioCatalog().tabItem { Label("Discover", systemImage: "circle.grid.2x2") }
            StudioIdentities().tabItem { Label("Identities", systemImage: "key") }
        }.tint(StudioStyle.lime).preferredColorScheme(.dark)
    }
}

private struct StudioLibrary: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)]) var imports: FetchedResults<Imported>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]) var signed: FetchedResults<Signed>
    @State private var showSigned = false
    @State private var importing = false
    @State private var pending = 0
    @State private var signing: AnyApp?
    @State private var delivering: AnyApp?
    @State private var deliveryMode = StudioDelivery.Mode.export
    @State private var deleting: AnyApp?
    @State private var alert = ""
    @ObservedObject private var downloads = DownloadManager.shared

    var body: some View {
        StudioPage(title: "Library") {
            Button { importing = true } label: {
                HStack {
                    Image(systemName: "shippingbox.fill").font(.largeTitle)
                    VStack(alignment: .leading) {
                        Text("Import IPA").font(.title2.bold())
                        Text("Choose from Files").font(.subheadline)
                    }
                    Spacer()
                    Image(systemName: "plus.circle.fill").font(.title2)
                }.padding(20).foregroundStyle(StudioStyle.ink)
                    .background(StudioStyle.lime, in: RoundedRectangle(cornerRadius: 22))
            }
            if pending > 0 || !downloads.downloads.isEmpty {
                ProgressView("Adding apps to your library…")
            }
            Picker("Library section", selection: $showSigned) {
                Text("Originals · \(imports.count)").tag(false)
                Text("Signed · \(signed.count)").tag(true)
            }.pickerStyle(.segmented)
            if showSigned {
                ForEach(signed, id: \.objectID) { row in
                    item(row) {
                        Menu {
                            Button("Export IPA") { deliveryMode = .export; delivering = AnyApp(base: row) }
                            Button("Sign with AltStore") { deliveryMode = .altstore; delivering = AnyApp(base: row) }
                            if row.certificate != nil {
                                Button("Install") { deliveryMode = .install; delivering = AnyApp(base: row) }
                            }
                        } label: { Image(systemName: "ellipsis.circle").font(.title2) }
                    }
                }
                if signed.isEmpty { Text("Your signed copies will appear here.").foregroundStyle(.secondary) }
            } else {
                ForEach(imports, id: \.objectID) { row in
                    item(row) {
                        Button("Sign") { signing = AnyApp(base: row) }.buttonStyle(.bordered)
                    }
                }
                if imports.isEmpty { Text("Import an IPA or get an app from Discover.").foregroundStyle(.secondary) }
            }
        }
        .sheet(isPresented: $importing) {
            FileImporterRepresentableView(allowedContentTypes: [.ipa, .tipa], allowsMultipleSelection: true) { urls in
                importing = false
                for url in urls {
                    pending += 1
                    FR.handlePackageFile(url) { error in
                        pending -= 1
                        if let error { alert = error.localizedDescription }
                    }
                }
            }
        }
        .sheet(item: $signing) { item in StudioSign(app: item.base) { showSigned = true } }
        .sheet(item: $delivering) { item in
            StudioDelivery(app: item.base, mode: deliveryMode)
        }
        .alert("Delete this copy?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { item in
            Button("Delete", role: .destructive) { Storage.shared.deleteApp(for: item.base) }
            Button("Cancel", role: .cancel) {}
        } message: { item in Text(item.base.name ?? "App") }
        .studioError($alert)
    }

    private func item<Action: View>(_ app: AppInfoPresentable, @ViewBuilder action: () -> Action) -> some View {
        HStack {
            Image(systemName: app.isSigned ? "checkmark.seal.fill" : "app.dashed")
                .foregroundStyle(StudioStyle.lime).font(.title2).frame(width: 37)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name ?? "App").font(.headline)
                Text(app.identifier ?? app.version ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            action()
        }.padding(14).background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 16))
        .contextMenu { Button("Delete copy", role: .destructive) { deleting = AnyApp(base: app) } }
    }
}

extension View {
    func studioError(_ message: Binding<String>) -> some View {
        alert("DSign", isPresented: Binding(get: { !message.wrappedValue.isEmpty }, set: {
            if !$0 { message.wrappedValue = "" }
        })) { Button("OK") { message.wrappedValue = "" } } message: { Text(message.wrappedValue) }
    }
}

private struct StudioSign: View {
    let app: AppInfoPresentable
    let finished: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dsign.identity") private var selection = "altstore"
    @AppStorage("dsign.glass") private var glass = false
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]) var keys: FetchedResults<CertificatePair>
    @State private var handoff: AnyApp?
    @State private var choosing = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        Group { if let handoff { StudioDelivery(app: handoff.base, mode: .altstore) } else { form } }
    }

    private var form: some View {
        StudioPage(title: "Sign a copy") {
            Text(app.name ?? "Imported app").font(.title2.bold())
            Button { choosing = true } label: {
                HStack {
                    Label(StudioIdentities.name(selection, keys: Array(keys)), systemImage: "key.fill")
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }.padding().background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 14))
            }
            if selection == "altstore" { Text(StudioIdentities.altInfo).font(.footnote).foregroundStyle(.secondary) }
            if selection == "local" { Text(StudioIdentities.localInfo).font(.footnote).foregroundStyle(.secondary) }
            Toggle("Try Liquid Glass", isOn: $glass)
            Button { Task { await sign() } } label: {
                Text(busy ? "Preparing…" : (selection == "altstore" ? "Continue with AltStore" : "Sign IPA")).bold().frame(maxWidth: .infinity).padding()
                    .foregroundStyle(StudioStyle.ink).background(StudioStyle.lime, in: Capsule())
            }
            Button("Cancel") { dismiss() }
        }.disabled(busy).interactiveDismissDisabled(busy)
            .sheet(isPresented: $choosing) { StudioIdentities(onSelect: { choosing = false }) }
            .studioError($error)
    }

    @MainActor private func sign() async {
        guard !busy else { return }
        busy = true
        var options = Options.defaultOptions
        options.experiment_supportLiquidGlass = glass
        var uuid = selection
        if selection.hasPrefix("nex:") {
            do {
                let name = String(selection.dropFirst(4))
                let entries = try await NexCatalog.listings()
                guard let entry = entries.first(where: { $0.name == name && $0.active }) else {
                    error = name + " is no longer listed as active. Choose another identity."
                    busy = false
                    return
                }
                guard let id = try await NexCatalog.match(entry, profiles: NexCatalog.profiles(from: Array(keys))) else {
                    error = "No authorized signing key matches " + name + " on this device. My AltStore identity can sign using your account."
                    busy = false
                    return
                }
                uuid = id
            } catch { self.error = error.localizedDescription; busy = false; return }
        } else if selection == "nex" {
            do {
                guard let match = try await NexCatalog.newestMatch(NexCatalog.profiles(from: Array(keys))) else {
                    error = "No available identity matches a current Nex profile."
                    busy = false
                    return
                }
                uuid = match.uuid
            } catch {
                self.error = error.localizedDescription
                busy = false
                return
            }
        }
        let certificate = keys.first { $0.uuid == uuid && !$0.revoked && ($0.expiration ?? .distantPast) > Date() }
        if selection == "local" || selection == "altstore" { options.signingOption = .adhoc }
        else if certificate == nil {
            error = "This certificate is unavailable. Select a different identity."
            busy = false
            return
        }
        FR.signCopy(app, using: options, icon: nil, certificate: certificate) { result in
            busy = false
            switch result {
            case .failure(let issue): error = issue.localizedDescription
            case .success(let id):
                finished()
                if selection == "altstore" {
                    let request: NSFetchRequest<Signed> = Signed.fetchRequest()
                    request.predicate = NSPredicate(format: "uuid == %@", id)
                    if let copy = try? Storage.shared.context.fetch(request).first {
                        handoff = AnyApp(base: copy)
                    } else { error = "Open the new copy in Signed to continue." }
                } else { dismiss() }
            }
        }
    }
}
