// TracePrivacyPolicy.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 개인정보 경계 — 빌더에서 고정되고 프로세스 수명 동안 불변
///
/// Remote Config 등 런타임 설정 스트림으로는 **완화할 수 없습니다**(R-5).
/// 원격 설정 오작동으로 수집 범위가 넓어지는 사고를 구조적으로 막습니다.
/// 가변 운영 값은 ``TraceRuntimeConfiguration``에 있습니다.
///
/// ## 기본값 정책
/// allowlist 계열(`allowedMetadataKeys`, `allowedErrorTypeNames`)은 `nil`이 기본입니다.
/// `nil`은 "허용 목록 미지정 = 필터링 없음"을 뜻합니다.
/// 빈 `Set`은 "전부 차단"이라는 다른 의미이므로 구분됩니다.
public struct TracePrivacyPolicy: Sendable {
    /// 외부로 내보낼 metadata 키 허용 목록. `nil`이면 키 필터링을 하지 않습니다.
    public let allowedMetadataKeys: Set<String>?

    /// 사용자 식별자 전달 허용 여부
    ///
    /// `false`면 ``UserContext/userId``와 로그에 첨부된 사용자 ID가 제거됩니다.
    /// - Note: `sessionId`는 사용자 식별자가 아니라 세션 상관 키이므로 유지됩니다.
    ///   세션 ID까지 막으려면 sanitizer 패턴으로 처리하세요.
    public let allowsUserIdentifier: Bool

    /// 디스크 영속화(크래시 스냅샷) 허용 여부
    public let allowsPersistence: Bool

    /// 외부 전송을 허용할 error 타입 이름 목록. `nil`이면 타입 필터링을 하지 않습니다.
    ///
    /// 타입 이름은 ``TraceError/errorTypeName``(`String(reflecting:)` 기준)과 비교합니다.
    public let allowedErrorTypeNames: Set<String>?

    /// 허용 목록에 없는 error 타입의 처리 방식
    public let unknownErrorPolicy: UnknownErrorPolicy

    /// 문자열 마스킹기. 원격으로 끌 수 없도록 privacy policy가 소유합니다.
    public let sanitizer: (any TraceSanitizer)?

    public init(
        allowedMetadataKeys: Set<String>? = nil,
        allowsUserIdentifier: Bool = true,
        allowsPersistence: Bool = true,
        allowedErrorTypeNames: Set<String>? = nil,
        unknownErrorPolicy: UnknownErrorPolicy = .replaceWithSafeEnvelope,
        sanitizer: (any TraceSanitizer)? = DefaultTraceSanitizer()
    ) {
        self.allowedMetadataKeys = allowedMetadataKeys
        self.allowsUserIdentifier = allowsUserIdentifier
        self.allowsPersistence = allowsPersistence
        self.allowedErrorTypeNames = allowedErrorTypeNames
        self.unknownErrorPolicy = unknownErrorPolicy
        self.sanitizer = sanitizer
    }

    /// 기본 정책 — 마스킹은 켜고 allowlist는 적용하지 않음
    public static let `default` = TracePrivacyPolicy()

    /// 마스킹·필터링을 모두 끈 정책 (테스트·로컬 디버깅 전용)
    public static let disabled = TracePrivacyPolicy(sanitizer: nil)

    /// sanitizer만 교체한 사본
    ///
    /// 빌더가 런치 인자(`-disableMasking`)를 반영할 때 사용합니다.
    /// **빌드 시점**의 결정이므로 "프로세스 수명 동안 불변" 계약을 깨지 않습니다.
    public func with(sanitizer newSanitizer: (any TraceSanitizer)?) -> TracePrivacyPolicy {
        TracePrivacyPolicy(
            allowedMetadataKeys: allowedMetadataKeys,
            allowsUserIdentifier: allowsUserIdentifier,
            allowsPersistence: allowsPersistence,
            allowedErrorTypeNames: allowedErrorTypeNames,
            unknownErrorPolicy: unknownErrorPolicy,
            sanitizer: newSanitizer
        )
    }
}

/// 허용 목록에 없는 error 타입 처리 방식
public enum UnknownErrorPolicy: Sendable, Equatable {
    /// 에러를 전달하지 않음
    case drop

    /// 내부 payload 없이 타입 이름만 담은 ``TraceRedactedError``로 대체
    case replaceWithSafeEnvelope
}
