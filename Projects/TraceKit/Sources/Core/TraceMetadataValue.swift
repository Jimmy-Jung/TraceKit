// TraceMetadataValue.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 메타데이터 값의 타입 안전한 표현
///
/// `AnyCodable`(`Any` + `@unchecked Sendable`)을 대체합니다.
/// 표현 가능한 값이 컴파일 타임에 고정되므로 런타임 인코딩 실패와
/// 동시성 안전성 우회가 함께 사라집니다.
///
/// ## 사용 예시
/// ```swift
/// await TraceKit.info("주문 생성", metadata: [
///     "item_count": .int(3),
///     "items": .array([.string("SKU-100")]),
/// ])
/// ```
///
/// - Note: JSON은 `100`과 `100.0`을 구분하지 않으므로 **정수값 `.double`은
///   디코딩 시 `.int`로 돌아옵니다** (예: `.double(100.0)` → 인코딩 `100` → `.int(100)`).
///   `AnyCodable` 시절과 동일한 의미론이며, 숫자 타입 충실도가 필요하면 명시적
///   태그를 함께 저장하세요. 디코딩 순서를 Double 우선으로 바꾸면 반대로 모든
///   정수가 `.double`로 깨지므로 채택하지 않습니다.
public enum TraceMetadataValue: Sendable, Codable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([TraceMetadataValue])
    case dictionary([String: TraceMetadataValue])
    case null

    // MARK: - Codable

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([TraceMetadataValue].self) {
            self = .array(array)
        } else if let dictionary = try? container.decode([String: TraceMetadataValue].self) {
            self = .dictionary(dictionary)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "TraceMetadataValue를 디코딩할 수 없습니다"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .int(value):
            try container.encode(value)
        case let .double(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(values):
            try container.encode(values)
        case let .dictionary(values):
            try container.encode(values)
        }
    }
}

// MARK: - Bridging

public extension TraceMetadataValue {
    /// 벤더 SDK 전달용 Foundation 표현
    ///
    /// 대부분의 벤더 SDK(`Crashlytics.setCustomValue`, `Analytics.logEvent`)가
    /// `Any`를 요구하므로 어댑터 경계에서만 사용합니다.
    var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case let .bool(value): return value
        case let .int(value): return value
        case let .double(value): return value
        case let .string(value): return value
        case let .array(values): return values.map(\.anyValue)
        case let .dictionary(values): return values.mapValues(\.anyValue)
        }
    }

    /// 스칼라 값의 문자열 표현 (컬렉션은 nil)
    ///
    /// 이름·프로퍼티에 문자열만 허용하는 벤더 API에 사용합니다.
    var stringValue: String? {
        switch self {
        case let .string(value): return value
        case let .int(value): return String(value)
        case let .double(value): return String(value)
        case let .bool(value): return String(value)
        case .null, .array, .dictionary: return nil
        }
    }
}

// MARK: - ExpressibleBy Literals

extension TraceMetadataValue: ExpressibleByNilLiteral {
    public init(nilLiteral _: ()) { self = .null }
}

extension TraceMetadataValue: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension TraceMetadataValue: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) { self = .int(value) }
}

extension TraceMetadataValue: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self = .double(value) }
}

extension TraceMetadataValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
}

extension TraceMetadataValue: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: TraceMetadataValue...) { self = .array(elements) }
}

extension TraceMetadataValue: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, TraceMetadataValue)...) {
        self = .dictionary(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

// MARK: - CustomStringConvertible

extension TraceMetadataValue: CustomStringConvertible {
    public var description: String {
        switch self {
        case .null: return "null"
        case let .bool(value): return String(value)
        case let .int(value): return String(value)
        case let .double(value): return String(value)
        case let .string(value): return value
        case let .array(values): return "[\(values.map(\.description).joined(separator: ", "))]"
        case let .dictionary(values):
            let pairs = values.keys.sorted().map { "\($0): \(values[$0]!.description)" }
            return "[\(pairs.joined(separator: ", "))]"
        }
    }
}
