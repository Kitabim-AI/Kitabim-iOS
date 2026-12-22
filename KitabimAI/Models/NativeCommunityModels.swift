import Foundation

nonisolated struct NativeContactRequest: Encodable {
    let name: String
    let email: String
    let interest: String
    let message: String
    var isValid: Bool {
        (1...255).contains(name.count) && (3...255).contains(email.count) &&
        (10...5000).contains(message.count) && ["editor", "developer", "other"].contains(interest) &&
        email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }
}

nonisolated struct NativeGraphData: Decodable {
    let nodes: [Node]
    let links: [Edge]
    struct Node: Decodable, Identifiable {
        let id: String
        let label: String
        let type: String?
        let year_hijri: Int?
        let year_gregorian: Int?
        let century_gregorian: Int?
        let context_summary: String?
    }
    struct Edge: Decodable {
        let id: String?
        let source: String
        let target: String
        let label: String?
        let book_id: String?
        let chunk_refs: [String]?
        let evidence: String?
    }
    func connections(to id: String) -> [Edge] { links.filter { $0.source == id || $0.target == id } }
}
