// DefaultTraceSanitizer.swift
// TraceKit
//
// Created by jimmy on 2025-12-15.

import Foundation

/// 기본 로그 정제기
/// - Note: 정규식 기반으로 민감 정보를 마스킹
public struct DefaultTraceSanitizer: TraceSanitizer {
    /// 활성화 여부
    public let isEnabled: Bool

    /// 민감 정보 패턴 목록
    private let patterns: [SensitiveDataPattern]

    public init(
        isEnabled: Bool = true,
        patterns: [SensitiveDataPattern] = SensitiveDataPattern.defaults
    ) {
        self.isEnabled = isEnabled
        self.patterns = patterns
    }

    public func sanitize(_ message: TraceMessage) -> TraceMessage {
        guard isEnabled else { return message }

        return TraceMessage(
            id: message.id,
            level: message.level,
            message: sanitizeText(message.message),
            category: message.category,
            metadata: message.metadata.map(sanitizeMetadata),
            userContext: message.userContext.map(sanitizeContext),
            timestamp: message.timestamp,
            file: message.file,
            function: message.function,
            line: message.line
        )
    }

    /// 텍스트에서 민감 정보 마스킹
    /// - Parameter text: 원본 텍스트
    /// - Returns: 마스킹된 텍스트
    private func sanitizeText(_ text: String) -> String {
        var result = text

        for pattern in patterns {
            let range = NSRange(result.startIndex..., in: result)
            result = pattern.regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: range,
                withTemplate: pattern.replacement
            )
        }

        return result
    }

    /// metadata의 문자열 값을 중첩 collection까지 재귀적으로 정제
    private func sanitizeValue(_ value: AnyCodable) -> AnyCodable {
        AnyCodable(sanitizeValue(value.value))
    }

    private func sanitizeValue(_ value: Any) -> Any {
        switch value {
        case let string as String:
            return sanitizeText(string)
        case let array as [AnyCodable]:
            return array.map { sanitizeValue($0.value) }
        case let dictionary as [String: AnyCodable]:
            return sanitizeDictionary(dictionary.mapValues(\.value))
        case let array as [Any]:
            return array.map(sanitizeValue)
        case let dictionary as [String: Any]:
            return sanitizeDictionary(dictionary)
        case is NSNull, is Bool, is Int, is Double:
            return value
        default:
            return sanitizeText(String(describing: value))
        }
    }

    private func sanitizeMetadata(_ metadata: [String: AnyCodable]) -> [String: AnyCodable] {
        var result: [String: AnyCodable] = [:]
        for key in metadata.keys.sorted() {
            guard let value = metadata[key] else { continue }
            let sanitizedKey = uniqueSanitizedKey(for: key, existingKeys: Set(result.keys))
            result[sanitizedKey] = sanitizeValue(value)
        }
        return result
    }

    private func sanitizeDictionary(_ dictionary: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for key in dictionary.keys.sorted() {
            guard let value = dictionary[key] else { continue }
            let sanitizedKey = uniqueSanitizedKey(for: key, existingKeys: Set(result.keys))
            result[sanitizedKey] = sanitizeValue(value)
        }
        return result
    }

    private func uniqueSanitizedKey(for key: String, existingKeys: Set<String>) -> String {
        let sanitizedKey = sanitizeText(key)
        guard existingKeys.contains(sanitizedKey) else { return sanitizedKey }

        var suffix = 2
        while existingKeys.contains("\(sanitizedKey)_\(suffix)") {
            suffix += 1
        }
        return "\(sanitizedKey)_\(suffix)"
    }

    private func sanitizeContext(_ context: UserContext) -> UserContext {
        UserContext(
            userId: context.userId.map(sanitizeText),
            sessionId: context.sessionId.map(sanitizeText),
            deviceId: sanitizeText(context.deviceId),
            appVersion: sanitizeText(context.appVersion),
            buildNumber: sanitizeText(context.buildNumber),
            osVersion: sanitizeText(context.osVersion),
            deviceModel: sanitizeText(context.deviceModel),
            environment: context.environment,
            customAttributes: sanitizeMetadata(context.customAttributes)
        )
    }
}

// MARK: - Builder

public extension DefaultTraceSanitizer {
    /// 빌더로 커스텀 패턴 추가
    struct Builder {
        private var patterns: [SensitiveDataPattern]
        private var isEnabled: Bool

        public init() {
            patterns = SensitiveDataPattern.defaults
            isEnabled = true
        }

        /// 기본 패턴 없이 시작
        public static func empty() -> Builder {
            var builder = Builder()
            builder.patterns = []
            return builder
        }

        /// 패턴 추가
        public func add(_ pattern: SensitiveDataPattern) -> Builder {
            var builder = self
            builder.patterns.append(pattern)
            return builder
        }

        /// 커스텀 패턴 추가
        public func add(
            name: String,
            pattern: String,
            replacement: String
        ) throws -> Builder {
            let customPattern = try SensitiveDataPattern(
                name: name,
                pattern: pattern,
                replacement: replacement
            )
            return add(customPattern)
        }

        /// 활성화 상태 설정
        public func enabled(_ isEnabled: Bool) -> Builder {
            var builder = self
            builder.isEnabled = isEnabled
            return builder
        }

        /// 빌드
        public func build() -> DefaultTraceSanitizer {
            DefaultTraceSanitizer(
                isEnabled: isEnabled,
                patterns: patterns
            )
        }
    }
}
