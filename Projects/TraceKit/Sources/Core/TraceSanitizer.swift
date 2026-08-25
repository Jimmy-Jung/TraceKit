// TraceSanitizer.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 민감정보 마스킹 프로토콜
///
/// 구현체는 **문자열 하나를 마스킹하는 방법**만 정의합니다.
/// 메시지·메타데이터·사용자 컨텍스트 등 구조 순회는 기본 구현이 담당하므로
/// 새 시멘틱 타입이 추가돼도 구현체를 고칠 필요가 없습니다.
public protocol TraceSanitizer: Sendable {
    /// 활성화 여부
    var isEnabled: Bool { get }

    /// 문자열에서 민감 정보를 마스킹
    func sanitizeText(_ text: String) -> String
}

// MARK: - 구조 순회 기본 구현

public extension TraceSanitizer {
    /// 메타데이터 값을 중첩 collection까지 재귀적으로 정제
    func sanitize(_ value: TraceMetadataValue) -> TraceMetadataValue {
        guard isEnabled else { return value }

        switch value {
        case let .string(text):
            return .string(sanitizeText(text))
        case let .array(values):
            return .array(values.map { sanitize($0) })
        case let .dictionary(values):
            return .dictionary(sanitize(values))
        case .int, .double, .bool, .null:
            return value
        }
    }

    /// 메타데이터 딕셔너리의 키와 값을 함께 정제
    ///
    /// 정제 결과 키가 충돌하면 `_2`, `_3` 접미사로 분리해 값 유실을 막습니다.
    func sanitize(_ metadata: [String: TraceMetadataValue]) -> [String: TraceMetadataValue] {
        guard isEnabled else { return metadata }

        var result: [String: TraceMetadataValue] = [:]
        for key in metadata.keys.sorted() {
            guard let value = metadata[key] else { continue }
            let uniqueKey = Self.uniqueKey(sanitizeText(key), existing: result.keys)
            result[uniqueKey] = sanitize(value)
        }
        return result
    }

    /// 로그 메시지 전체 정제
    func sanitize(_ message: TraceMessage) -> TraceMessage {
        guard isEnabled else { return message }

        return message.with(
            message: sanitizeText(message.message),
            metadata: message.metadata.map { sanitize($0) },
            userContext: message.userContext.map { sanitize($0) }
        )
    }

    /// 사용자 컨텍스트 정제
    func sanitize(_ context: UserContext) -> UserContext {
        guard isEnabled else { return context }

        return UserContext(
            userId: context.userId.map(sanitizeText),
            sessionId: context.sessionId.map(sanitizeText),
            deviceId: sanitizeText(context.deviceId),
            appVersion: sanitizeText(context.appVersion),
            buildNumber: sanitizeText(context.buildNumber),
            osVersion: sanitizeText(context.osVersion),
            deviceModel: sanitizeText(context.deviceModel),
            environment: context.environment,
            customAttributes: sanitize(context.customAttributes)
        )
    }

    private static func uniqueKey<Keys: Collection>(
        _ key: String,
        existing: Keys
    ) -> String where Keys.Element == String {
        guard existing.contains(key) else { return key }

        var suffix = 2
        while existing.contains("\(key)_\(suffix)") {
            suffix += 1
        }
        return "\(key)_\(suffix)"
    }
}
