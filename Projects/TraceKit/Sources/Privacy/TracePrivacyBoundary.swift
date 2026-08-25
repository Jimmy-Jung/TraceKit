// TracePrivacyBoundary.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 모든 외부 전송·디스크 저장 앞단의 단일 정제 지점
///
/// 로그 문자열만이 아니라 ``TraceError``·``TraceEvent``·``TraceScreenView``·
/// ``UserContext``·``TraceDiagnostic``·크래시 스냅샷 전체에 같은 정책을 적용합니다.
/// 채널이 늘어나도 정제 누락이 생기지 않도록 ``TraceSignal`` 단위로 진입점을 하나만 둡니다.
public struct TracePrivacyBoundary: Sendable {
    /// 적용 중인 불변 정책
    public let policy: TracePrivacyPolicy

    public init(policy: TracePrivacyPolicy) {
        self.policy = policy
    }

    /// 디스크 영속화가 허용되는지
    public var allowsPersistence: Bool { policy.allowsPersistence }

    // MARK: - Signal

    /// 시그널을 정제한다. `nil`이면 정책상 전달하지 않는다.
    public func sanitize(_ signal: TraceSignal) -> TraceSignal? {
        switch signal {
        case let .log(message):
            return .log(sanitize(message))
        case let .error(error):
            return sanitize(error).map(TraceSignal.error)
        case let .event(event):
            return .event(event.with(properties: sanitize(event.properties)))
        case let .screenView(screen):
            return .screenView(screen.with(properties: sanitize(screen.properties)))
        case let .spanStarted(span):
            return .spanStarted(span.with(metadata: sanitize(span.metadata)))
        case let .spanEnded(span):
            return .spanEnded(span.with(metadata: sanitize(span.metadata)))
        case let .userContext(context):
            return .userContext(context.map(sanitize))
        case let .diagnostic(diagnostic):
            return .diagnostic(diagnostic.with(metadata: sanitize(diagnostic.metadata)))
        }
    }

    // MARK: - 타입별 정제

    /// 로그 메시지 정제 — 본문 마스킹 + 메타데이터 allowlist + 사용자 식별자 정책
    public func sanitize(_ message: TraceMessage) -> TraceMessage {
        let sanitizer = policy.sanitizer
        return message.with(
            message: sanitizer.map { $0.sanitizeText(message.message) },
            metadata: message.metadata.map { sanitize($0) },
            userContext: message.userContext.map(sanitize)
        )
    }

    /// 에러 정제 — 타입 allowlist 판정 후 metadata 정제
    ///
    /// 허용 목록에 없는 타입은 ``UnknownErrorPolicy``에 따라 드롭되거나
    /// ``TraceRedactedError``로 대체됩니다. "Error 타입 보존"은
    /// privacy policy가 허용한 타입에 한하며 개인정보 보호보다 우선하지 않습니다.
    ///
    /// - Warning: 정제 대상은 `metadata`뿐입니다. 통과한 `error`의 내부 payload
    ///   (`NSError.userInfo`, `localizedDescription`)는 코어가 일반적으로 안전하게
    ///   재작성할 수 없어 **원본 그대로** 어댑터에 전달됩니다. payload에 PII가
    ///   섞일 수 있는 타입은 allowlist에 넣지 말거나 앱에서 안전한 error 타입으로
    ///   변환한 뒤 기록하세요.
    public func sanitize(_ error: TraceError) -> TraceError? {
        let sanitizedMetadata = sanitize(error.metadata)

        guard let allowedTypes = policy.allowedErrorTypeNames else {
            return error.with(metadata: sanitizedMetadata)
        }

        guard !allowedTypes.contains(error.errorTypeName) else {
            return error.with(metadata: sanitizedMetadata)
        }

        switch policy.unknownErrorPolicy {
        case .drop:
            return nil
        case .replaceWithSafeEnvelope:
            return error.with(
                error: TraceRedactedError(originalTypeName: error.errorTypeName),
                metadata: sanitizedMetadata
            )
        }
    }

    /// 사용자 컨텍스트 정제 — 식별자 정책 적용 후 마스킹
    public func sanitize(_ context: UserContext) -> UserContext {
        var result = policy.sanitizer?.sanitize(context) ?? context

        if !policy.allowsUserIdentifier {
            result.userId = nil
        }

        if let allowedKeys = policy.allowedMetadataKeys {
            result.customAttributes = result.customAttributes.filter { allowedKeys.contains($0.key) }
        }

        return result
    }

    /// 메타데이터 정제 — allowlist 필터 후 값 마스킹
    public func sanitize(
        _ metadata: [String: TraceMetadataValue]
    ) -> [String: TraceMetadataValue] {
        var filtered = metadata
        if let allowedKeys = policy.allowedMetadataKeys {
            filtered = filtered.filter { allowedKeys.contains($0.key) }
        }
        return policy.sanitizer?.sanitize(filtered) ?? filtered
    }
}
