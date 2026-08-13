import Foundation

enum CanonicalJSON {
    static func string(_ value: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes])
        let encoded = String(decoding: data, as: UTF8.self)
        return String(encoded.dropFirst().dropLast())
    }

    static func object(_ fields: [(String, String)]) -> Data {
        let body = fields.map { "\(string($0.0)):\($0.1)" }.joined(separator: ",")
        return Data("{\(body)}".utf8)
    }

    static func array(_ values: [String]) -> String {
        "[\(values.joined(separator: ","))]"
    }

}
