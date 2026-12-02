import Foundation

public enum ByteFormat {
    /// Formats bytes the way Finder does (base 10), e.g. "31 GB".
    public static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return formatter.string(fromByteCount: bytes)
    }
}

public enum DurationFormat {
    /// A short, coarse duration such as "3 h" or "2 d".
    public static func string(_ interval: TimeInterval) -> String {
        let hours = interval / 3600
        if hours < 1 { return "\(max(0, Int(interval / 60))) min" }
        if hours < 48 { return "\(Int(hours)) h" }
        return "\(Int(hours / 24)) d"
    }
}

enum JSON {
    static func encoder(pretty: Bool = false) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension KeyedDecodingContainer {
    func decode<T: Decodable>(_ key: Key, default value: @autoclosure () -> T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? value()
    }
}
