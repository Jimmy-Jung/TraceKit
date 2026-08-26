// FirebaseRemoteConfigProvider.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebaseRemoteConfig
import Foundation
import TraceKit

/// Firebase Remote Config를 제어 평면 슬롯으로 감싸는 레퍼런스 provider
///
/// Remote Config는 Firebase 제품이다. 데이터 평면(destination)만 추상화하면
/// Sentry+Mixpanel 스택으로 교체할 때 "런타임 동적 설정"이 통째로 소실된다.
/// 이 provider가 그 반쪽 캡슐화를 메운다.
///
/// ## 스트림 계약 (R-7)
/// 1. 구독마다 새 스트림을 만든다.
/// 2. **현재 snapshot을 첫 값으로** 방출한다.
/// 3. snapshot 캡처와 listener 등록을 같은 actor 구간에서 끝내 그 사이의 갱신을 놓치지 않는다.
/// 4. `onTermination`에서 listener를 해제한다.
///
/// ## 원격으로 바꿀 수 없는 것
/// sanitizer·허용 metadata 키·user identifier·persistence는 여기 없다.
/// 개인정보 경계는 빌더에서 고정되고 프로세스 수명 동안 불변이다(R-5).
///
/// ## Remote Config 키
/// | 키 | 타입 | 매핑 |
/// |---|---|---|
/// | `tracekit_min_level` | String | `minimumLevel` |
/// | `tracekit_sampling_rate` | Double | `defaultPolicy.sampleRate` |
/// | `tracekit_rate_limit_per_minute` | Int (0이면 미적용) | `defaultPolicy.rateLimit` |
/// | `tracekit_enable_crashlytics` | Bool | `firebase.crashlytics` 활성/비활성 |
/// | `tracekit_enable_analytics` | Bool | `firebase.analytics`·`mixpanel.analytics` 활성/비활성 |
/// | `tracekit_enable_performance` | Bool | `firebase.performance` 활성/비활성 |
/// | `tracekit_enable_sanitizer` | Bool | **무시** — 개인정보 경계는 원격 완화 불가(R-5) |
/// | `tracekit_demo_variant` | String | A/B Test 데모 표시값 |
actor FirebaseRemoteConfigProvider: TraceConfigProvider {
    private static let displayedKeys = [
        "tracekit_min_level",
        "tracekit_sampling_rate",
        "tracekit_enable_crashlytics",
        "tracekit_enable_analytics",
        "tracekit_enable_performance",
        "tracekit_enable_sanitizer",
        "tracekit_demo_variant",
    ]

    private let remoteConfig: RemoteConfig
    private var continuations: [UUID: AsyncStream<TraceRuntimeConfiguration>.Continuation] = [:]
    private var listenerRegistration: ConfigUpdateListenerRegistration?

    /// 기준 설정 — 원격 값이 없는 필드는 여기서 가져온다.
    private let base: TraceRuntimeConfiguration

    init(
        remoteConfig: RemoteConfig = RemoteConfig.remoteConfig(),
        base: TraceRuntimeConfiguration = .default
    ) {
        self.remoteConfig = remoteConfig
        self.base = base
    }

    deinit {
        listenerRegistration?.remove()
    }

    // MARK: - TraceConfigProvider

    func configurations() async -> AsyncStream<TraceRuntimeConfiguration> {
        let id = UUID()
        var captured: AsyncStream<TraceRuntimeConfiguration>.Continuation?

        let stream = AsyncStream<TraceRuntimeConfiguration>(
            bufferingPolicy: .bufferingNewest(1)
        ) { continuation in
            captured = continuation
        }

        guard let continuation = captured else { return stream }

        // ① 현재 snapshot 방출 ② listener 등록 — 같은 actor 구간에서 끝낸다.
        continuation.yield(currentConfiguration())
        continuations[id] = continuation
        startListeningIfNeeded()

        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }

        return stream
    }

    // MARK: - 수동 갱신

    /// 캐시 만료를 기다리지 않고 즉시 가져온다 (설정 화면의 "지금 새로고침").
    @discardableResult
    func fetchAndActivate(ignoringCache: Bool = false) async -> Bool {
        do {
            if ignoringCache {
                try await remoteConfig.fetch(withExpirationDuration: 0)
                try await remoteConfig.activate()
            } else {
                _ = try await remoteConfig.fetchAndActivate()
            }
            broadcast()
            return true
        } catch {
            // 실패해도 마지막 정상 설정을 유지한다. 민감 값 없이 사유만 남긴다.
            await TraceKit.warning(
                "Remote Config 가져오기 실패",
                category: "Configuration",
                metadata: ["reason": .string(String(describing: type(of: error)))]
            )
            return false
        }
    }

    /// 모든 스트림을 종료한다.
    func finish() {
        listenerRegistration?.remove()
        listenerRegistration = nil
        for continuation in continuations.values {
            continuation.finish()
        }
        continuations.removeAll()
    }

    func snapshot() -> RemoteConfigSnapshot {
        makeSnapshot(fetchState: fetchState)
    }

    func fetchAndSnapshot(ignoringCache: Bool = false) async -> RemoteConfigSnapshot {
        let success = await fetchAndActivate(ignoringCache: ignoringCache)
        let resolvedFetchState: RemoteConfigFetchState = success
            ? .success
            : (fetchState == .throttled ? .throttled : .failure)
        return makeSnapshot(fetchState: resolvedFetchState)
    }

    private func makeSnapshot(fetchState: RemoteConfigFetchState) -> RemoteConfigSnapshot {
        RemoteConfigSnapshot(
            minLevel: TraceLevel.from(remoteConfig["tracekit_min_level"].stringValue) ?? .info,
            samplingRate: remoteConfig["tracekit_sampling_rate"].numberValue.doubleValue,
            isCrashlyticsEnabled: remoteConfig["tracekit_enable_crashlytics"].boolValue,
            isAnalyticsEnabled: remoteConfig["tracekit_enable_analytics"].boolValue,
            isPerformanceEnabled: remoteConfig["tracekit_enable_performance"].boolValue,
            isSanitizerEnabled: remoteConfig["tracekit_enable_sanitizer"].boolValue,
            demoExperimentVariant: DemoExperimentVariant(
                remoteValue: remoteConfig["tracekit_demo_variant"].stringValue
            ),
            valueSource: RemoteConfigValueSource.summarized(Self.displayedKeys.map(valueSource(for:))),
            fetchState: fetchState,
            lastFetchTime: remoteConfig.lastFetchTime
        )
    }

    // MARK: - Private

    private func startListeningIfNeeded() {
        guard listenerRegistration == nil else { return }

        listenerRegistration = remoteConfig.addOnConfigUpdateListener { [weak self] update, error in
            guard error == nil, update != nil else { return }
            Task { await self?.activateAndBroadcast() }
        }
    }

    private func activateAndBroadcast() async {
        do {
            let changed = try await remoteConfig.activate()
            guard changed else { return }

            broadcast()
            await MainActor.run {
                NotificationCenter.default.post(name: .remoteConfigRealtimeDidUpdate, object: nil)
            }
        } catch {
            await TraceKit.warning(
                "Remote Config 실시간 활성화 실패",
                category: "Configuration",
                metadata: ["reason": .string(String(describing: type(of: error)))]
            )
        }
    }

    private func broadcast() {
        let configuration = currentConfiguration()
        for continuation in continuations.values {
            continuation.yield(configuration)
        }
    }

    private func removeContinuation(_ id: UUID) {
        continuations.removeValue(forKey: id)
        guard continuations.isEmpty else { return }

        listenerRegistration?.remove()
        listenerRegistration = nil
    }

    private var fetchState: RemoteConfigFetchState {
        switch remoteConfig.lastFetchStatus {
        case .noFetchYet: .notFetched
        case .success: .success
        case .failure: .failure
        case .throttled: .throttled
        @unknown default: .failure
        }
    }

    private func valueSource(for key: String) -> RemoteConfigValueSource {
        switch remoteConfig[key].source {
        case .remote: .remote
        case .default: .defaultValue
        case .static: .staticValue
        @unknown default: .staticValue
        }
    }

    /// Remote Config 값을 런타임 설정으로 변환한다.
    ///
    /// - Note: 값 유효성 최종 판정은 코어(`TraceRuntimeConfiguration.validated`)가 한다.
    ///   여기서는 타입 변환만 담당하고 범위를 임의로 보정하지 않는다 —
    ///   보정해 버리면 잘못된 원격 값이 조용히 적용된다.
    private func currentConfiguration() -> TraceRuntimeConfiguration {
        var configuration = base

        let levelString = remoteConfig["tracekit_min_level"].stringValue
        if let level = TraceLevel.from(levelString) {
            configuration.minimumLevel = level
        }

        var policy = configuration.defaultPolicy ?? DestinationPolicy()
        if let sampleRate = remoteConfig["tracekit_sampling_rate"].numberValue as? Double {
            policy.sampleRate = sampleRate
        }

        let ratePerMinute = remoteConfig["tracekit_rate_limit_per_minute"].numberValue.intValue
        policy.rateLimit = ratePerMinute > 0 ? .perMinute(ratePerMinute) : nil
        configuration.defaultPolicy = policy

        // 벤더 슬롯 on/off. `tracekit_enable_sanitizer`는 의도적으로 읽지 않는다 —
        // 원격 설정이 개인정보 경계를 완화할 수 없어야 한다(R-5).
        var disabled: Set<String> = []
        let slotKeys: [(key: String, identifier: String)] = [
            ("tracekit_enable_crashlytics", "firebase.crashlytics"),
            ("tracekit_enable_analytics", "firebase.analytics"),
            ("tracekit_enable_analytics", "mixpanel.analytics"),
            ("tracekit_enable_performance", "firebase.performance"),
        ]
        for slot in slotKeys where !remoteConfig[slot.key].boolValue {
            disabled.insert(slot.identifier)
        }
        configuration.disabledDestinationIDs = disabled

        return configuration
    }
}

// MARK: - 기본값

extension FirebaseRemoteConfigProvider {
    /// Remote Config 기본값 — `FirebaseApp.configure()` 직후 1회 등록한다.
    static func registerDefaults(on remoteConfig: RemoteConfig = .remoteConfig()) {
        remoteConfig.setDefaults([
            "tracekit_min_level": "debug" as NSObject,
            "tracekit_sampling_rate": 1.0 as NSObject,
            "tracekit_rate_limit_per_minute": 0 as NSObject,
            "tracekit_enable_crashlytics": true as NSObject,
            "tracekit_enable_analytics": true as NSObject,
            "tracekit_enable_performance": true as NSObject,
            "tracekit_enable_sanitizer": true as NSObject,
            "tracekit_demo_variant": "baseline" as NSObject,
        ])
    }
}
