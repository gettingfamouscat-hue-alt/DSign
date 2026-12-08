import Foundation

enum StudioFeedDirectory {
	static let featuredURLs: [URL] = [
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

	static func sourceURL(_ line: String) -> URL? {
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

}
