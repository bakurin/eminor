import Foundation

/// The reply to a request: a result object or an error.
public enum ControlResponse: Equatable, Sendable {
    case success(JSONValue)
    case failure(ControlError)

    /// The reply as one JSON object with sorted keys, followed by `\n`.
    public var line: Data {
        let reply: JSONValue
        switch self {
        case .success(let result):
            reply = .object(["ok": .bool(true), "result": result])
        case .failure(let error):
            reply = .object([
                "ok": .bool(false),
                "error": .object([
                    "code": .string(error.code.rawValue),
                    "message": .string(error.message),
                ]),
            ])
        }
        return Self.encodeLine(reply)
    }

    /// Reads a reply line; the trailing `\n` is optional.
    ///
    /// Returns `nil` when the data does not follow the protocol: not a JSON object, no boolean `ok`, a success
    /// without `result`, or an error without a string `code` and `message`.
    public static func parse(_ line: Data) -> ControlResponse? {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: line),
            case .object(let fields) = value,
            case .bool(let isOK)? = fields["ok"]
        else {
            return nil
        }
        if isOK {
            return fields["result"].map { .success($0) }
        }
        guard case .object(let error)? = fields["error"],
            case .string(let code)? = error["code"],
            case .string(let message)? = error["message"]
        else {
            return nil
        }
        return .failure(ControlError(code: ControlError.Code(rawValue: code), message: message))
    }

    static func encodeLine(_ value: JSONValue) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // A JSONValue built from strings, numbers and containers always encodes; a non-finite double is the only
        // failure and the protocol never produces one
        let body = (try? encoder.encode(value)) ?? Data("{}".utf8)
        return body + Data("\n".utf8)
    }
}
