//
//  SourcesAddView.swift
//  Feather
//
//  Created by samara on 1.05.2025.
//

import SwiftUI
import NimbleViews
import AltSourceKit
import NimbleJSON
import OSLog
import UIKit.UIImpactFeedbackGenerator

// MARK: - View
struct SourcesAddView: View {
	typealias RepositoryDataHandler = Result<ASRepository, Error>
	@Environment(\.dismiss) var dismiss

	private let _dataService = NBFetchService()
	
	@State private var _filteredRecommendedSourcesData: [(url: URL, data: ASRepository)] = []
	private func _refreshFilteredRecommendedSourcesData() {
		let filtered = recommendedSourcesData
			.filter { (url, data) in
				let id = data.id ?? url.absoluteString
				return !Storage.shared.sourceExists(id)
			}
			.sorted { lhs, rhs in
				if lhs.data.apps.count != rhs.data.apps.count {
					return lhs.data.apps.count > rhs.data.apps.count
				}
				let lhsName = lhs.data.name ?? ""
				let rhsName = rhs.data.name ?? ""
				return lhsName.localizedCaseInsensitiveCompare(rhsName) == .orderedAscending
			}
		_filteredRecommendedSourcesData = filtered
	}
	
	@State var recommendedSourcesData: [(url: URL, data: ASRepository)] = []
	let recommendedSources: [URL] = [
		"https://raw.githubusercontent.com/bebound/AltGallery/refs/heads/master/all-apps.json",
		"https://quarksources.github.io/quantumsource.json",
		"https://raw.githubusercontent.com/claration/Feather/refs/heads/main/app-repo.json",
		"https://raw.githubusercontent.com/Aidoku/Aidoku/altstore/apps.json",
		"https://github.com/chachillie/Flycast-iOS/raw/main/flycast-ios.json",
		"https://xitrix.github.io/iTorrent/AltStore.json",
		"https://altstore.oatmealdome.me/",
		"https://raw.githubusercontent.com/LiveContainer/LiveContainer/refs/heads/main/apps.json",
		"https://pokemmo.com/altstore",
		"https://provenance-emu.com/apps.json",
		"https://community-apps.sidestore.io/sidecommunity.json",
		"https://alt.getutm.app",
		"https://raw.githubusercontent.com/paigely/Navic/refs/heads/master/app-repo.json",
		"https://stikdebug.xyz/index.json",
		"https://apps.manicemu.site/altstore",
		"https://alt.crystall1ne.dev",
		"https://mikevillarroel.github.io/mikebuilds-source/originals.json"
	].map { URL(string: $0)! }
	
	@State private var _isImporting = false
	@State private var _sourceURL = ""
	@State private var importMessage = ""
	
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("Add Source"), displayMode: .inline) {
			Form {
				NBSection("Source links") {
					TextEditor(text: $_sourceURL)
						.frame(minHeight: 88)
						.accessibilityLabel("Source links, one per line")
						.autocorrectionDisabled()
						.keyboardType(.URL)
						.textInputAutocapitalization(.never)
				} footer: {
					Text("Paste one AltStore JSON feed per line. GitHub file links and raw links both work.")
					if !importMessage.isEmpty { Text(importMessage).foregroundStyle(.secondary) }
					Text(verbatim: "[\(String.localized("Learn more about how to setup a repository..."))](https://faq.altstore.io/developers/make-a-source)")
				}
				
				Section {
					Button(.localized("Import"), systemImage: "square.and.arrow.down") {
						importSources(UIPasteboard.general.string ?? "")
					}
					
					Button(.localized("Export"), systemImage: "doc.on.doc") {
						let sources = Storage.shared.getSources()
						guard !sources.isEmpty else {
							UIAlertController.showAlertWithOk(
								title: .localized("Error"),
								message: .localized("No sources to export")
							)
							return
						}
						UIPasteboard.general.string = sources.map {
							$0.sourceURL!.absoluteString
						}.joined(separator: "\n")
						UIAlertController.showAlertWithOk(
							title: .localized("Success"),
							message: .localized("Sources copied to clipboard")
						) {
							dismiss()
						}
					}
				} footer: {
					Text(.localized("Supports importing from KravaSign/MapleSign and ESign."))
				}
				
				if !_filteredRecommendedSourcesData.isEmpty {
					NBSection(.localized("Featured")) {
						ForEach(_filteredRecommendedSourcesData, id: \.url) { (url, source) in
							HStack(spacing: 2) {
								FRIconCellView(
									title: source.name ?? .localized("Unknown"),
									subtitle: "\(source.apps.count) apps · \(url.host ?? url.absoluteString)",
									iconUrl: source.currentIconURL
								)
								Button {
									Storage.shared.addSource(url, repository: source) { _ in
										_refreshFilteredRecommendedSourcesData()
									}
								} label: {
									NBButton(.localized("Add"), systemImage: "arrow.down", style: .text)
								}
							}
						}
					} footer: {
						Text(.localized("Open an [issue](https://github.com/claration/Feather/issues) on GitHub if you want your source to be featured."))
					}
				}
			}
			.toolbar {
				NBToolbarButton(role: .cancel)
				
				if !_isImporting {
					NBToolbarButton(
						.localized("Save"),
						style: .text,
						placement: .confirmationAction,
						isDisabled: _sourceURL.isEmpty
					) {
						importSources(_sourceURL)
					}
				} else {
					ToolbarItem(placement: .confirmationAction) {
						ProgressView()
					}
				}
			}
			.animation(.default, value: _filteredRecommendedSourcesData.map { $0.data.id ?? "" })
			.task {
				await _fetchRecommendedRepositories()
			}
		}
	}
	
	private func _fetchRecommendedRepositories() async {
		let fetched = await _concurrentFetchRepositories(from: recommendedSources)
		await MainActor.run {
			recommendedSourcesData = fetched
			_refreshFilteredRecommendedSourcesData()
		}
	}
	
	@MainActor
	private func importSources(_ input: String) {
		guard !_isImporting else { return }
		let lines = ASDeobfuscator.decode(with: input)
		guard !lines.isEmpty else {
			importMessage = "Enter at least one source link."
			return
		}
		_isImporting = true
		importMessage = ""
		Task {
			var failed: [String] = []
			var seen = Set<URL>()
			for line in lines {
				guard let url = Self.sourceURL(line) else {
					failed.append(line)
					continue
				}
				guard seen.insert(url).inserted else { continue }
				do {
					let repo = try await fetchRepository(url)
					Storage.shared.addSource(url, repository: repo) { error in
						if error != nil { failed.append(line) }
					}
				} catch {
					failed.append(line)
				}
			}
			_isImporting = false
			if failed.isEmpty {
				dismiss()
			} else {
				_sourceURL = failed.joined(separator: "\n")
				importMessage = "Could not import the links still listed. Check that each opens an AltStore JSON feed, then retry."
			}
		}
	}

	private static func sourceURL(_ line: String) -> URL? {
		guard var parts = URLComponents(string: line),
		      ["https", "http"].contains(parts.scheme?.lowercased() ?? ""),
		      let host = parts.host, !host.isEmpty else { return nil }
		var path = parts.percentEncodedPath.split(separator: "/")
		if host.lowercased() == "github.com", path.count >= 5, path[2] == "blob" {
			path.remove(at: 2)
			parts.host = "raw.githubusercontent.com"
			parts.percentEncodedPath = "/" + path.joined(separator: "/")
			parts.query = nil
			parts.fragment = nil
		}
		return parts.url
	}

	private func fetchRepository(_ url: URL) async throws -> ASRepository {
		try await withCheckedThrowingContinuation { continuation in
			_dataService.fetch(from: url) { (result: RepositoryDataHandler) in
				continuation.resume(with: result)
			}
		}
	}

	private func _concurrentFetchRepositories(from urls: [URL]) async -> [(url: URL, data: ASRepository)] {
		await withTaskGroup(of: (URL, ASRepository)?.self) { group in
			for url in urls {
				group.addTask {
					guard let repo = try? await fetchRepository(url) else { return nil }
					return (url, repo)
				}
			}
			var results: [(URL, ASRepository)] = []
			for await result in group {
				if let result { results.append(result) }
			}
			return results
		}
	}
}
