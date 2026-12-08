import Foundation

enum NexCatalog {
	@MainActor
	static func profiles(from certificates: [CertificatePair]) -> [Data: String] {
		var profiles = [Data: String]()
		for cert in certificates where !cert.revoked && (cert.expiration ?? .distantPast) > Date() {
			guard let uuid = cert.uuid, let url = Storage.shared.getFile(.provision, from: cert),
			      let data = try? Data(contentsOf: url) else { continue }
			profiles[data] = uuid
		}
		return profiles
	}

	struct Entry: Decodable, Identifiable {
		let id: Int
		let name: String
		let valid_from: String
		let valid_to: String
	}

	private static func fetch(_ path: String) async throws -> Data {
		let base = URL(string: "https://sideloading.net/api/certificates/")!
		let request = URLRequest(url: base.appendingPathComponent(path),
		                         cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
		let (data, response) = try await URLSession.shared.data(for: request)
		guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
			throw URLError(.badServerResponse)
		}
		return data
	}

	static func currentEntries() async throws -> [Entry] {
		let data = try await fetch("list/signed")
		let entries = try JSONDecoder().decode([Entry].self, from: data)
		let format = DateFormatter()
		format.locale = Locale(identifier: "en_US_POSIX")
		format.timeZone = TimeZone(secondsFromGMT: 0)
		format.dateFormat = "MMM d HH:mm:ss yyyy zzz"
		let now = Date()
		let current = entries.compactMap { entry -> (Entry, Date)? in
			guard let issued = format.date(from: entry.valid_from), issued <= now,
			      let expires = format.date(from: entry.valid_to), expires > now else { return nil }
			return (entry, issued)
		}.sorted { $0.1 > $1.1 }
		return current.map { $0.0 }
	}

	static func match(_ entry: Entry, profiles: [Data: String]) async throws -> String? {
		guard !profiles.isEmpty else { return nil }
		let profile = try await fetch("download/\(entry.id)/cert.mobileprovision")
		return profiles[profile]
	}

	static func newestMatch(_ profiles: [Data: String]) async throws -> (uuid: String, name: String)? {
		guard !profiles.isEmpty else { return nil }
		for entry in try await currentEntries() {
			if let uuid = try await match(entry, profiles: profiles) { return (uuid, entry.name) }
		}
		return nil
	}
}
