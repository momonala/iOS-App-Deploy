import Foundation

public enum JSON {
    public static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    /// devicectl wraps everything it prints in `result`.
    static func decodeResult<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decode(Envelope<T>.self, from: data).result
    }

    private struct Envelope<Result: Decodable>: Decodable { let result: Result }
}
