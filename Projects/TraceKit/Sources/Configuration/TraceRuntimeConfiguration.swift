// TraceRuntimeConfiguration.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 원격으로 조정해도 안전한 운영 설정
///
/// 운영 값의 **유일한 진실 공급원**입니다. 샘플링·레이트리밋·로그 버퍼링 값이
/// 여기서 파생되므로 설정이 이원화되지 않습니다(M-1).
///
/// 개인정보 경계(``TracePrivacyPolicy``)는 여기 포함되지 않습니다.
/// 원격 설정이 sanitizer를 끄거나 허용 metadata 키를 늘리거나 user identifier·
/// persistence를 새로 허용할 수 없어야 하기 때문입니다(R-5).
public struct TraceRuntimeConfiguration: Sendable, Equatable {
    /// 파사드 단계의 최소 레벨. 여기서 걸리면 메시지 생성 자체를 하지 않습니다(H-4).
    public var minimumLevel: TraceLevel

    /// 통과시킬 카테고리. nil이면 전 카테고리 허용
    public var enabledCategories: Set<String>?

    /// 목적지별 정책 (identifier 단위, 해당 목적지의 **전 채널**에 적용)
    ///
    /// - Note: 빌더의 채널별 기준 정책보다 입도가 거칩니다. 원격 정책을 지정하면
    ///   해당 identifier의 모든 채널(예: crashlytics의 log·error)이 같은 값을 씁니다.
    ///   채널별 원격 제어가 필요해지면 key를 `identifier/channel`로 확장하는 것이
    ///   다음 단계입니다 — 현재는 의도적 단순화.
    public var destinationPolicies: [String: DestinationPolicy]

    /// `destinationPolicies`에 항목이 없는 목적지에 적용할 정책
    ///
    /// 원격에서 전역 샘플링을 한 번에 낮출 때 사용합니다.
    /// 지정하면 빌더가 준 기준 정책을 **대체**합니다.
    public var defaultPolicy: DestinationPolicy?

    /// 활성 목적지 목록. nil이면 전부 활성
    public var enabledDestinationIDs: Set<String>?

    /// 비활성 목적지 목록. ``enabledDestinationIDs``보다 우선합니다.
    ///
    /// 등록된 목적지 목록을 모르는 provider(런치 인자 등)가 배제만 표현할 수 있게 둡니다.
    /// ``validated(againstRegistered:)``가 두 값을 하나의 활성 집합으로 정규화합니다.
    public var disabledDestinationIDs: Set<String>

    /// 로그 채널 버퍼링 override. nil이면 빌더 설정을 유지합니다.
    public var logBuffering: TraceLogBufferingPolicy?

    public init(
        minimumLevel: TraceLevel = .verbose,
        enabledCategories: Set<String>? = nil,
        destinationPolicies: [String: DestinationPolicy] = [:],
        defaultPolicy: DestinationPolicy? = nil,
        enabledDestinationIDs: Set<String>? = nil,
        disabledDestinationIDs: Set<String> = [],
        logBuffering: TraceLogBufferingPolicy? = nil
    ) {
        self.minimumLevel = minimumLevel
        self.enabledCategories = enabledCategories
        self.destinationPolicies = destinationPolicies
        self.defaultPolicy = defaultPolicy
        self.enabledDestinationIDs = enabledDestinationIDs
        self.disabledDestinationIDs = disabledDestinationIDs
        self.logBuffering = logBuffering
    }

    /// 기본 설정 — 전부 통과
    public static let `default` = TraceRuntimeConfiguration()

    /// 디버그용 설정
    public static let debug = TraceRuntimeConfiguration(minimumLevel: .verbose)

    /// 프로덕션용 설정
    public static let production = TraceRuntimeConfiguration(
        minimumLevel: .info,
        defaultPolicy: DestinationPolicy(sampleRate: 0.1)
    )

    // MARK: - 검증

    /// 원격 값을 신뢰하지 않고 검사한 뒤 정규화한다.
    ///
    /// - `sampleRate`는 `0...1`, rate limit의 count·interval은 양수여야 합니다.
    /// - `destinationPolicies`/`enabledDestinationIDs`는 등록된 identifier의 부분집합이어야 합니다.
    /// - `disabledDestinationIDs`의 **미등록 ID는 무시**합니다 — 없는 것을 끄는 지시는 무해하며,
    ///   stale 플래그 하나(예: 제거된 어댑터의 `-disableConsole`) 때문에 나머지 설정 전체가
    ///   유실되면 안 되기 때문입니다.
    /// - 통과하면 두 목적지 집합을 하나의 활성 집합으로 합쳐 반환합니다.
    ///
    /// - Returns: 정규화된 설정. 실패하면 ``TraceConfigurationError``.
    public func validated(
        againstRegistered registeredIdentifiers: Set<String>
    ) -> Result<TraceRuntimeConfiguration, TraceConfigurationError> {
        if let defaultPolicy, !defaultPolicy.isValid {
            return .failure(.invalidPolicy(destinationID: nil))
        }

        for (identifier, policy) in destinationPolicies {
            guard registeredIdentifiers.contains(identifier) else {
                return .failure(.unknownDestinationID(identifier))
            }
            guard policy.isValid else {
                return .failure(.invalidPolicy(destinationID: identifier))
            }
        }

        if let logBuffering, !logBuffering.isValid {
            return .failure(.invalidLogBuffering)
        }

        if let enabledDestinationIDs {
            let unknown = enabledDestinationIDs.subtracting(registeredIdentifiers)
            if let first = unknown.sorted().first {
                return .failure(.unknownDestinationID(first))
            }
        }

        var normalized = self
        // 미등록 disable ID는 무해하므로 걸러내기만 한다 — 전체 설정 거부 사유가 아니다.
        let knownDisabled = disabledDestinationIDs.intersection(registeredIdentifiers)
        let enabled = (enabledDestinationIDs ?? registeredIdentifiers)
            .subtracting(knownDisabled)
        normalized.enabledDestinationIDs = enabled
        normalized.disabledDestinationIDs = []
        return .success(normalized)
    }
}

// MARK: - Error

/// 런타임 설정 검증 실패 사유
///
/// - Note: 진단 로그에 남기므로 민감 값을 담지 않습니다. identifier와 필드 이름만 포함합니다.
public enum TraceConfigurationError: Error, Sendable, Equatable {
    /// 등록되지 않은 목적지 identifier
    case unknownDestinationID(String)

    /// 범위 밖 sampleRate 또는 유효하지 않은 rate limit. `nil`이면 기본 정책
    case invalidPolicy(destinationID: String?)

    /// 유효하지 않은 로그 버퍼링 값
    case invalidLogBuffering
}

extension TraceConfigurationError: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .unknownDestinationID(identifier):
            return "등록되지 않은 destination identifier: \(identifier)"
        case let .invalidPolicy(identifier):
            return "유효하지 않은 destination policy: \(identifier ?? "default")"
        case .invalidLogBuffering:
            return "유효하지 않은 로그 버퍼링 설정"
        }
    }
}
