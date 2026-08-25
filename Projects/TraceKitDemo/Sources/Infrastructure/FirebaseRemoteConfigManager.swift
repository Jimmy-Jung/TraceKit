// FirebaseRemoteConfigManager.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebaseRemoteConfig
import Foundation
import TraceKit

enum RemoteConfigValueSource: Equatable, Sendable {
    case remote
    case defaultValue
    case staticValue
    case mixed

    static func summarized(_ sources: [Self]) -> Self {
        guard let first = sources.first else { return .staticValue }
        return sources.allSatisfy { $0 == first } ? first : .mixed
    }
}

enum RemoteConfigFetchState: Equatable, Sendable {
    case notFetched
    case success
    case failure
    case throttled
}

struct RemoteConfigSnapshot: Equatable, Sendable {
    let minLevel: TraceLevel
    let samplingRate: Double
    let isCrashlyticsEnabled: Bool
    let isAnalyticsEnabled: Bool
    let isPerformanceEnabled: Bool
    let isSanitizerEnabled: Bool
    let valueSource: RemoteConfigValueSource
    let fetchState: RemoteConfigFetchState
    let lastFetchTime: Date?
}

/// 데모 UI용 Remote Config 조회·갱신 파사드
///
/// **설정을 TraceKit에 적용하는 책임은 이 타입에 없다.**
/// 적용은 빌더에 등록된 ``FirebaseRemoteConfigProvider`` 스트림이 담당한다(§4.6).
/// 이 타입은 화면에 현재 값을 보여주고 수동 갱신을 트리거하는 얇은 래퍼다.
///
/// ## Remote Config 키
/// - `tracekit_min_level`: 최소 로그 레벨
/// - `tracekit_sampling_rate`: 샘플링 비율 (0.0 ~ 1.0)
/// - `tracekit_rate_limit_per_minute`: 분당 전달 상한 (0이면 미적용)
/// - `tracekit_enable_crashlytics` / `_analytics` / `_performance`: 벤더 슬롯 on/off
/// - `tracekit_enable_sanitizer`: **표시 전용**. 원격으로 마스킹을 끌 수 없다(R-5).
actor FirebaseRemoteConfigManager {
    private let provider: FirebaseRemoteConfigProvider

    init(remoteConfig: RemoteConfig = .remoteConfig(), fetchInterval: TimeInterval = 3600) {
        FirebaseRemoteConfigProvider.registerDefaults(on: remoteConfig)

        let settings = RemoteConfigSettings()
        settings.minimumFetchInterval = fetchInterval
        remoteConfig.configSettings = settings

        provider = FirebaseRemoteConfigProvider(remoteConfig: remoteConfig)
    }

    /// 빌더에 넘길 제어 평면 provider
    nonisolated var configProvider: FirebaseRemoteConfigProvider { provider }

    // MARK: - 갱신

    /// 캐시 정책을 따르는 일반 갱신
    @discardableResult
    func fetchAndActivate() async -> RemoteConfigSnapshot {
        await provider.fetchAndSnapshot()
    }

    /// 캐시를 무시한 즉시 갱신 (설정 화면의 "지금 새로고침")
    @discardableResult
    func fetchAndActivateImmediately() async -> RemoteConfigSnapshot {
        await provider.fetchAndSnapshot(ignoringCache: true)
    }

    /// provider 스트림을 종료한다.
    func stopRealtimeUpdates() async {
        await provider.finish()
    }

    // MARK: - 조회 (표시 전용)

    func snapshot() async -> RemoteConfigSnapshot {
        await provider.snapshot()
    }
}

// MARK: - Notification

extension Notification.Name {
    static let remoteConfigRealtimeDidUpdate = Notification.Name("remoteConfigRealtimeDidUpdate")
}
