import Foundation

@main
struct CatalogCheck {
    static func main() {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "MMM d HH:mm:ss yyyy zzz"
        let rows = NexCatalog.parseTable("""
        ## Certificates
        | Certificate | Status | Valid From | Valid To |
        | :----- | :----- | :----- | :----- |
        | Sample A | ✅ Signed | Jan 1 00:00:00 2000 GMT | Jan 1 00:00:00 2099 GMT |
        | Sample B | ❌ Revoked | Jan 1 00:00:00 2000 GMT | Jan 1 00:00:00 2099 GMT |
        | Sample C | Signed | Jan 1 00:00:00 2000 GMT | Jan 1 00:00:00 2001 GMT |
        ## Certificates missing P12
        | Sample D | Signed | Jan 1 00:00:00 2000 GMT | Jan 1 00:00:00 2099 GMT |
        """, format: format)
        precondition(rows.map(\.label) == ["Listed active", "Revoked", "Expired", "Missing identity"])
        precondition(rows.filter(\.active).map(\.name) == ["Sample A"])
    }
}
