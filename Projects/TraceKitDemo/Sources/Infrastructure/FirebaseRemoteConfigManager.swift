// FirebaseRemoteConfigManager.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebaseRemoteConfig
import Foundation
import TraceKit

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
    private let remoteConfig: RemoteConfig
    private let provider: FirebaseRemoteConfigProvider

    init(remoteConfig: RemoteConfig = .remoteConfig(), fetchInterval: TimeInterval = 3600) {
        FirebaseRemoteConfigProvider.registerDefaults(on: remoteConfig)

        let settings = RemoteConfigSettings()
        settings.minimumFetchInterval = fetchInterval
        remoteConfig.configSettings = settings

        self.remoteConfig = remoteConfig
        provider = FirebaseRemoteConfigProvider(remoteConfig: remoteConfig)
    }

    /// 빌더에 넘길 제어 평면 provider
    nonisolated var configProvider: FirebaseRemoteConfigProvider { provider }

    // MARK: - 갱신

    /// 캐시 정책을 따르는 일반 갱신
    @discardableResult
    func fetchAndActivate() async -> Bool {
        let success = await provider.fetchAndActivate()
        await postUpdateNotification()
        return success
    }

    /// 캐시를 무시한 즉시 갱신 (설정 화면의 "지금 새로고침")
    @discardableResult
    func fetchAndActivateImmediately() async -> Bool {
        let success = await provider.fetchAndActivate(ignoringCache: true)
        await postUpdateNotification()
        return success
    }

    /// 현재 원격 값을 TraceKit에 반영하도록 provider에 재방출을 요청한다.
    ///
    /// 실제 적용은 provider 스트림 → `TraceKit.configure(_:)` 경로에서 일어나며,
    /// 코어가 값을 검증한 뒤에만 반영한다. 잘못된 값은 마지막 정상 설정을 유지한다(DoD 10).
    func applyToTraceKit() async {
        await fetchAndActivate()
    }

    /// provider 스트림을 종료한다.
    func stopRealtimeUpdates() async {
        await provider.finish()
    }

    // MARK: - 조회 (표시 전용)

    var minimumTraceLevel: TraceLevel {
        TraceLevel.from(remoteConfig["tracekit_min_level"].stringValue) ?? .info
    }

    var samplingRate: Double {
        remoteConfig["tracekit_sampling_rate"].numberValue.doubleValue
    }

    var rateLimitPerMinute: Int {
        remoteConfig["tracekit_rate_limit_per_minute"].numberValue.intValue
    }

    var isCrashlyticsEnabled: Bool {
        remoteConfig["tracekit_enable_crashlytics"].boolValue
    }

    var isAnalyticsEnabled: Bool {
        remoteConfig["tracekit_enable_analytics"].boolValue
    }

    var isPerformanceEnabled: Bool {
        remoteConfig["tracekit_enable_performance"].boolValue
    }

    /// - Warning: 표시 전용. 이 값이 false여도 마스킹은 꺼지지 않는다.
    ///   개인정보 경계는 빌더에서 고정되고 프로세스 수명 동안 불변이다(R-5).
    var isSanitizerEnabled: Bool {
        remoteConfig["tracekit_enable_sanitizer"].boolValue
    }

    // MARK: - Private

    @MainActor
    private func postUpdateNotification() {
        NotificationCenter.default.post(name: .remoteConfigDidUpdate, object: nil)
    }
}

// MARK: - Notification

extension Notification.Name {
    static let remoteConfigDidUpdate = Notification.Name("remoteConfigDidUpdate")
}
