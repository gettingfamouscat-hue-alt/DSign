import Foundation
import CryptoKit

enum NexCatalog {
    struct Entry: Identifiable {
        let name: String
        let status: String
        let issued: Date?
        let expires: Date?
        let apiID: Int?
        var id: String { name }

        var label: String {
            if status.localizedCaseInsensitiveContains("revoked") { return "Revoked" }
            if status.localizedCaseInsensitiveContains("missing") { return "Missing identity" }
            guard let issued, let expires else { return "Unconfirmed" }
            if expires <= Date() { return "Expired" }
            if issued > Date() { return "Not yet valid" }
            let words = status.lowercased().split { !$0.isLetter }
            return words.contains("signed") ? "Listed active" : "Unconfirmed"
        }
        var active: Bool { label == "Listed active" }
    }

    private struct Record: Decodable {
        let id: Int
        let name: String
        let status: String
        let valid_from: String?
        let valid_to: String?
    }

    private static let base = URL(string: "https://sideloading.net/api/certificates/")!
    private static let statusTable = URL(string: "https://raw.githubusercontent.com/NexSideloading/certificates/main/README.md")!

    private static func fetch(_ url: URL) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func listings() async throws -> [Entry] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "MMM d HH:mm:ss yyyy zzz"
        var entries: [Entry]
        do {
            let data = try await fetch(base.appendingPathComponent("list/all"))
            entries = try JSONDecoder().decode([Record].self, from: data).map { item in
                Entry(name: item.name, status: item.status, issued: item.valid_from.flatMap(format.date(from:)),
                      expires: item.valid_to.flatMap(format.date(from:)), apiID: item.id)
            }
        } catch {
            try Task.checkCancellation()
            let data = try await fetch(statusTable)
            guard let markdown = String(data: data, encoding: .utf8) else { throw URLError(.cannotParseResponse) }
            entries = parseTable(markdown, format: format)
            guard !entries.isEmpty else { throw URLError(.cannotParseResponse) }
        }
        return entries.sorted { left, right in
            if left.active != right.active { return left.active }
            if left.issued != right.issued { return (left.issued ?? .distantPast) > (right.issued ?? .distantPast) }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    static func parseTable(_ markdown: String, format: DateFormatter) -> [Entry] {
        var inTable = false
        var missing = false
        var entries = [Entry]()
        for line in markdown.components(separatedBy: .newlines) {
            if line.hasPrefix("#") {
                inTable = line.lowercased().hasPrefix("## certificates")
                missing = line.localizedCaseInsensitiveContains("missing")
                continue
            }
            guard inTable, line.hasPrefix("|") else { continue }
            let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 6, !fields[1].isEmpty, fields[1] != "Certificate",
                  fields[1].contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let status = missing && !fields[2].localizedCaseInsensitiveContains("revoked") ? "Missing identity" : fields[2]
            entries.append(Entry(name: fields[1], status: status, issued: format.date(from: fields[3]),
                                 expires: format.date(from: fields[4]), apiID: nil))
        }
        return entries
    }

    static func match(_ entry: Entry, profiles: [Data: String]) async throws -> String? {
        guard entry.active, !profiles.isEmpty else { return nil }
        if let id = entry.apiID {
            let profile = try await fetch(base.appendingPathComponent("download/\(id)/cert.mobileprovision"))
            return profiles[profile]
        }
        // GitHub supplies public file hashes. Match the local public profile without uploading it.
        struct FileMetadata: Decodable { let name: String; let sha: String }
        let directory = URL(string: "https://api.github.com/repos/NexSideloading/certificates/contents/")!
        let data = try await fetch(directory.appendingPathComponent(entry.name))
        let hashes = Set(try JSONDecoder().decode([FileMetadata].self, from: data)
            .filter { $0.name.lowercased().hasSuffix(".mobileprovision") }.map(\.sha))
        for (profile, uuid) in profiles {
            var blob = Data("blob \(profile.count)\0".utf8)
            blob.append(profile)
            let sha = Insecure.SHA1.hash(data: blob).map { String(format: "%02x", $0) }.joined()
            if hashes.contains(sha) { return uuid }
        }
        return nil
    }

    static func newestMatch(_ profiles: [Data: String]) async throws -> (uuid: String, name: String)? {
        guard !profiles.isEmpty else { return nil }
        for entry in try await listings() where entry.active {
            if let uuid = try await match(entry, profiles: profiles) { return (uuid, entry.name) }
        }
        return nil
    }
}
