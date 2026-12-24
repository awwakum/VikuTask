import Foundation

/// Tri-state wrapper for partial PATCH/POST updates: omit key, explicitly encode `null`, or encode a new value.
public enum PatchField<Value: Sendable>: Sendable {
    case unchanged
    case clear
    case value(Value)
}

extension PatchField: Equatable where Value: Equatable {}

extension KeyedEncodingContainer {
    /// Encodes a `PatchField` only when changed; `.clear` encodes an explicit JSON `null`.
    mutating func encodePatch<T: Encodable>(
        _ patch: PatchField<T>,
        forKey key: Key
    ) throws {
        switch patch {
        case .unchanged:
            break
        case .clear:
            try encodeNil(forKey: key)
        case .value(let val):
            try encode(val, forKey: key)
        }
    }

    /// Encodes a date `PatchField` as ISO8601 UTC string or explicit JSON `null`.
    mutating func encodeDatePatch(
        _ patch: PatchField<Date>,
        forKey key: Key
    ) throws {
        switch patch {
        case .unchanged:
            break
        case .clear:
            try encodeNil(forKey: key)
        case .value(let date):
            try encode(VikunjaDateCoding.formatISO8601(date), forKey: key)
        }
    }
}
