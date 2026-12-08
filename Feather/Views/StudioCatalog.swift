import SwiftUI
import AltSourceKit

struct StudioCatalog: View {
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)]) var sources: FetchedResults<AltSource>
    @StateObject private var model = SourcesViewModel.shared
    @State private var query = ""
    @State private var managing = false
    @State private var fetching = false
    @ObservedObject private var downloads = DownloadManager.shared

    private struct Listing: Identifiable {
        let source: String
        let app: ASRepository.App
        let url: URL
        var id: String { source + "|" + (app.id ?? "") + "|" + url.absoluteString }
    }

    private var results: [Listing] {
        var seen = Set<String>()
        return sources.flatMap { source -> [Listing] in
            guard let repo = model.sources[source] else { return [] }
            return repo.apps.compactMap { app in
                guard let url = app.currentDownloadUrl,
                      query.isEmpty || (app.name ?? "").localizedCaseInsensitiveContains(query) else { return nil }
                let item = Listing(source: repo.name ?? source.name ?? "Source", app: app, url: url)
                return seen.insert(item.id).inserted ? item : nil
            }
        }
    }

    var body: some View {
        StudioPage(title: "Discover") {
            HStack {
                Label("\(sources.count) sources", systemImage: "antenna.radiowaves.left.and.right")
                Spacer()
                Button("Manage sources") { managing = true }.buttonStyle(.bordered)
            }
            TextField("Search all apps", text: $query).textFieldStyle(.roundedBorder)
            if fetching { ProgressView("Reading sources…") }
            if !fetching && results.isEmpty {
                Text(sources.isEmpty ? "Add a featured catalog or paste your own feed links." : "No apps found. Pull down to refresh your sources.").foregroundStyle(.secondary)
            }
            LazyVStack(spacing: 9) {
                ForEach(results) { item in
                    HStack(spacing: 12) {
                        AsyncImage(url: item.app.iconURL) { image in image.resizable().scaledToFill() } placeholder: {
                            Image(systemName: "square.grid.2x2").foregroundStyle(StudioStyle.lime)
                        }.frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading) {
                            Text(item.app.name ?? "App").bold()
                            Text(item.source).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            _ = downloads.startDownload(from: item.url)
                        } label: { Image(systemName: "arrow.down.circle.fill").font(.title2) }
                            .disabled(downloads.downloads.contains { $0.url == item.url })
                            .accessibilityLabel("Get \(item.app.name ?? "app")")
                    }.padding(12).background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }.sheet(isPresented: $managing) { StudioFeeds() }
        .task(id: sources.map(\.objectID)) { await refresh() }
        .refreshable { await refresh() }
    }

    private func refresh() async {
        fetching = true
        await model.fetchSources(sources, refresh: true)
        fetching = false
    }
}

private struct StudioFeeds: View {
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)]) var sources: FetchedResults<AltSource>
    @State private var links = ""
    @State private var busy = false
    @State private var note = ""
    @State private var featured: [(url: URL, repo: ASRepository)] = []

    var body: some View {
        StudioPage(title: "Sources") {
            Button("Done") { dismiss() }.frame(maxWidth: .infinity, alignment: .trailing)
            Text("Feed links").font(.headline)
            TextEditor(text: $links).frame(minHeight: 75).autocorrectionDisabled()
                .textInputAutocapitalization(.never).keyboardType(.URL)
                .accessibilityLabel("One feed URL per line")
            Text("Paste one AltStore or GitHub JSON link per line.").font(.footnote).foregroundStyle(.secondary)
            Button(busy ? "Adding…" : "Add links") { Task { await addLinks() } }
                .buttonStyle(.bordered).disabled(links.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
            if !note.isEmpty { Text(note).font(.footnote) }
            if !sources.isEmpty {
                Text("Your feeds").font(.title2.bold())
                ForEach(sources, id: \.objectID) { source in
                    HStack {
                        Text(source.name ?? "Source")
                        Spacer()
                        Button(role: .destructive) { Storage.shared.deleteSource(for: source) } label: {
                            Image(systemName: "minus.circle")
                        }.accessibilityLabel("Remove \(source.name ?? "source")")
                    }
                }
            }
            Text("Featured").font(.title2.bold())
            ForEach(featured, id: \.url) { item in
                let exists = sources.contains { $0.identifier == (item.repo.id ?? item.url.absoluteString) }
                HStack {
                    VStack(alignment: .leading) {
                        Text(item.repo.name ?? "Source").bold()
                        Text("\(item.repo.apps.count) apps").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(exists ? "Added" : "Add") { save(item.repo, at: item.url) }.disabled(exists)
                }.padding().background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 14))
            }
        }.interactiveDismissDisabled(busy)
        .task {
            await withTaskGroup(of: (URL, ASRepository)?.self) { group in
                for url in StudioFeedDirectory.featuredURLs {
                    group.addTask {
                        guard let repo = try? await Self.fetch(url) else { return nil }
                        return (url, repo)
                    }
                }
                for await result in group {
                    if let (url, repo) = result {
                        featured.append((url, repo))
                        featured.sort { $0.repo.apps.count > $1.repo.apps.count }
                    }
                }
            }
        }
    }

    private static func fetch(_ url: URL) async throws -> ASRepository {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(ASRepository.self, from: data)
    }

    private func save(_ repo: ASRepository, at url: URL) {
        Storage.shared.addSource(url, repository: repo) { error in
            if let error { note = error.localizedDescription }
        }
    }

    @MainActor private func addLinks() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var failed: [String] = []
        for line in ASDeobfuscator.decode(with: links) {
            guard let url = StudioFeedDirectory.sourceURL(line) else { failed.append(line); continue }
            do {
                let repo = try await Self.fetch(url)
                Storage.shared.addSource(url, repository: repo) { if $0 != nil { failed.append(line) } }
            } catch { failed.append(line) }
        }
        links = failed.joined(separator: "\n")
        note = failed.isEmpty ? "Sources saved." : "Check the remaining links and try again."
    }
}
