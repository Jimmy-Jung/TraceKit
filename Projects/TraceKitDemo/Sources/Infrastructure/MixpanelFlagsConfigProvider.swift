// MixpanelFlagsConfigProvider.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-26.

#if canImport(Mixpanel)
    import Foundation
    import Mixpanel
    import TraceKit

    /// Mixpanel Feature Flags에서 읽은 원격 값
    ///
    /// SDK의 `MixpanelFlagVariant`는 값이 `Any?`라 `Sendable`이 아니다.
    /// 경계에서 이 타입으로 접어 actor 사이로 넘긴다.
    struct MixpanelFlagValues: Equatable, Sendable {
        var minLevel: String?
        var samplingRate: Double?
        var rateLimitPerMinute: Int?
        var isCrashlyticsEnabled: Bool?
        var isAnalyticsEnabled: Bool?
        var isPerformanceEnabled: Bool?
        var demoVariant: String?

        static let empty = MixpanelFlagValues()
    }

    /// SDK 호출 경계 — 테스트에서 대체한다.
    protocol MixpanelFlagsClient: Sendable {
        /// 원격에서 flag를 다시 받아온다.
        func loadFlags() async -> Bool

        /// 현재 활성 flag를 한 번에 읽는다. 아직 준비되지 않았으면 `nil`.
        func currentValues() async -> MixpanelFlagValues?
    }

    /// 실제 Mixpanel SDK를 호출하는 구현
    struct LiveMixpanelFlagsClient: MixpanelFlagsClient {
        func loadFlags() async -> Bool {
            await withCheckedContinuation { continuation in
                Mixpanel.mainInstance().flags.loadFlags { success in
                    continuation.resume(returning: success)
                }
            }
        }

        func currentValues() async -> MixpanelFlagValues? {
            // SDK가 `MixpanelFlags!`로 노출하므로 로컬 변수에서는 optional로 추론된다.
            guard let flags = Mixpanel.mainInstance().flags, flags.areFlagsReady() else {
                return nil
            }

            // 변환을 completion 안에서 끝내고 Sendable 값만 밖으로 넘긴다.
            return await withCheckedContinuation { continuation in
                flags.getAllVariants { variants in
                    continuation.resume(returning: Self.values(from: variants))
                }
            }
        }

        static func values(from variants: [String: MixpanelFlagVariant]) -> MixpanelFlagValues {
            var values = MixpanelFlagValues.empty
            values.minLevel = string(variants["tracekit_min_level"])
            values.samplingRate = double(variants["tracekit_sampling_rate"])
            values.rateLimitPerMinute = int(variants["tracekit_rate_limit_per_minute"])
            values.isCrashlyticsEnabled = bool(variants["tracekit_enable_crashlytics"])
            values.isAnalyticsEnabled = bool(variants["tracekit_enable_analytics"])
            values.isPerformanceEnabled = bool(variants["tracekit_enable_performance"])
            values.demoVariant = string(variants["tracekit_demo_variant"])
            // `tracekit_enable_sanitizer`는 의도적으로 읽지 않는다 —
            // 원격 값이 개인정보 경계를 완화할 수 없어야 한다(R-5).
            return values
        }

        // Dynamic Config payload는 콘솔 입력 텍스트가 **문자열로만** 저장·전송된다
        // (실측: 숫자 payload는 서버가 400으로 거부하고, 값은 `"\"0.5\""`처럼
        // JSON 문자열로 감싸여 내려온다). 감싼 따옴표를 벗긴 뒤 타입별로 파싱한다.
        private static func unquoted(_ variant: MixpanelFlagVariant?) -> String? {
            guard let text = variant?.value as? String else { return nil }
            if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
                return String(text.dropFirst().dropLast())
            }
            return text
        }

        private static func string(_ variant: MixpanelFlagVariant?) -> String? {
            unquoted(variant)
        }

        private static func bool(_ variant: MixpanelFlagVariant?) -> Bool? {
            if let flag = variant?.value as? Bool { return flag }
            if let text = unquoted(variant) {
                switch text.lowercased() {
                case "true": return true
                case "false": return false
                default: break
                }
            }
            if let number = variant?.value as? NSNumber { return number.boolValue }
            return nil
        }

        private static func double(_ variant: MixpanelFlagVariant?) -> Double? {
            if let number = variant?.value as? Double { return number }
            if let text = unquoted(variant), let number = Double(text) { return number }
            if let number = variant?.value as? NSNumber { return number.doubleValue }
            return nil
        }

        private static func int(_ variant: MixpanelFlagVariant?) -> Int? {
            if let number = variant?.value as? Int { return number }
            if let text = unquoted(variant), let number = Int(text) { return number }
            if let number = variant?.value as? NSNumber { return number.intValue }
            return nil
        }
    }

    /// Mixpanel Feature Flags를 제어 평면 슬롯으로 감싸는 provider
    ///
    /// `FirebaseRemoteConfigProvider`와 **같은 슬롯**을 채웁니다. 제어 평면이
    /// Firebase에 묶여 있지 않다는 것을 두 번째 구현으로 보여 주는 것이 목적입니다.
    ///
    /// ## Firebase Remote Config와 다른 점
    /// Mixpanel Feature Flags에는 realtime 갱신 listener가 없습니다. 값이 바뀌면
    /// ``refresh()``로 다시 받아와야 합니다. 그래서 이 provider는 스트림을 열 때
    /// 마지막으로 받아 둔 값을 방출하고, 새 값은 명시적 갱신에서만 흘려보냅니다.
    ///
    /// ## 스트림 계약 (R-7)
    /// 1. 구독마다 새 스트림을 만든다.
    /// 2. **현재 snapshot을 첫 값으로** 방출한다.
    /// 3. snapshot 캡처와 구독자 등록을 같은 actor 구간에서 끝낸다.
    /// 4. `onTermination`에서 구독자를 지운다.
    ///
    /// ## 원격으로 바꿀 수 없는 것
    /// sanitizer·허용 metadata 키·user identifier·persistence는 여기 없습니다.
    /// 개인정보 경계는 빌더에서 고정되고 프로세스 수명 동안 불변입니다(R-5).
    actor MixpanelFlagsConfigProvider: TraceConfigProvider {
        /// 콘솔에 정의해야 하는 flag 이름
        static let flagNames = [
            "tracekit_min_level",
            "tracekit_sampling_rate",
            "tracekit_rate_limit_per_minute",
            "tracekit_enable_crashlytics",
            "tracekit_enable_analytics",
            "tracekit_enable_performance",
            "tracekit_demo_variant",
        ]

        private let client: any MixpanelFlagsClient
        private let base: TraceRuntimeConfiguration
        private var values: MixpanelFlagValues = .empty
        private var continuations: [UUID: AsyncStream<TraceRuntimeConfiguration>.Continuation] = [:]

        init(
            client: any MixpanelFlagsClient = LiveMixpanelFlagsClient(),
            base: TraceRuntimeConfiguration = .default
        ) {
            self.client = client
            self.base = base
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

            // ① 현재 snapshot 방출 ② 구독자 등록 — 같은 actor 구간에서 끝낸다.
            continuation.yield(currentConfiguration())
            continuations[id] = continuation

            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id) }
            }

            return stream
        }

        // MARK: - 수동 갱신

        /// 원격 flag를 다시 받아 구독자에게 방출한다.
        ///
        /// 실패하면 마지막으로 성공한 값을 유지합니다.
        @discardableResult
        func refresh() async -> Bool {
            guard await client.loadFlags() else {
                await TraceKit.warning(
                    "Mixpanel Feature Flags 가져오기 실패",
                    category: "Configuration"
                )
                return false
            }

            guard let latest = await client.currentValues() else {
                await TraceKit.warning(
                    "Mixpanel Feature Flags 아직 준비되지 않음",
                    category: "Configuration"
                )
                return false
            }

            guard latest != values else { return true }

            values = latest
            broadcast()
            return true
        }

        /// 마지막으로 받아 둔 flag 값
        func snapshot() -> MixpanelFlagValues { values }

        /// 모든 스트림을 종료한다.
        func finish() {
            for continuation in continuations.values {
                continuation.finish()
            }
            continuations.removeAll()
        }

        // MARK: - Private

        private func broadcast() {
            let configuration = currentConfiguration()
            for continuation in continuations.values {
                continuation.yield(configuration)
            }
        }

        private func currentConfiguration() -> TraceRuntimeConfiguration {
            var configuration = base

            if let level = values.minLevel.flatMap(TraceLevel.from) {
                configuration.minimumLevel = level
            }

            var policy = configuration.defaultPolicy ?? DestinationPolicy()
            if let sampleRate = values.samplingRate {
                policy.sampleRate = sampleRate
            }
            if let perMinute = values.rateLimitPerMinute {
                policy.rateLimit = perMinute > 0 ? .perMinute(perMinute) : nil
            }
            configuration.defaultPolicy = policy

            // 벤더 슬롯 on/off. flag가 없으면 건드리지 않는다.
            var disabled: Set<String> = []
            if values.isCrashlyticsEnabled == false {
                disabled.insert("firebase.crashlytics")
            }
            if values.isAnalyticsEnabled == false {
                disabled.insert("firebase.analytics")
                disabled.insert("mixpanel.analytics")
            }
            if values.isPerformanceEnabled == false {
                disabled.insert("firebase.performance")
            }
            configuration.disabledDestinationIDs = disabled

            return configuration
        }

        private func removeContinuation(_ id: UUID) {
            continuations.removeValue(forKey: id)
        }
    }
#endif
