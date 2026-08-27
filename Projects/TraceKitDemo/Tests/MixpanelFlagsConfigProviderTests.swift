// MixpanelFlagsConfigProviderTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-26.

import Mixpanel
import Testing
import TraceKit
@testable import TraceKitDemo

/// 지정한 값을 그대로 돌려주는 스텁 — 실패 경로도 재현한다.
private actor FlagsClientStub: MixpanelFlagsClient {
    private var values: MixpanelFlagValues?
    private let loadSucceeds: Bool
    private(set) var loadCount = 0

    init(values: MixpanelFlagValues?, loadSucceeds: Bool = true) {
        self.values = values
        self.loadSucceeds = loadSucceeds
    }

    func loadFlags() async -> Bool {
        loadCount += 1
        return loadSucceeds
    }

    func currentValues() async -> MixpanelFlagValues? { values }

    func replace(with newValues: MixpanelFlagValues?) {
        values = newValues
    }
}

@Suite("Mixpanel Feature Flags 제어 평면")
struct MixpanelFlagsConfigProviderTests {
    @Test("구독하면 현재 snapshot을 첫 값으로 방출한다")
    func emitsCurrentSnapshotFirst() async {
        let stub = FlagsClientStub(values: MixpanelFlagValues(minLevel: "warning"))
        let provider = MixpanelFlagsConfigProvider(client: stub)

        await provider.refresh()
        var iterator = await provider.configurations().makeAsyncIterator()
        let first = await iterator.next()

        #expect(first?.minimumLevel == .warning)
    }

    @Test("refresh 전에는 기준 설정을 방출한다")
    func emitsBaseBeforeRefresh() async {
        var base = TraceRuntimeConfiguration.default
        base.minimumLevel = .info
        let stub = FlagsClientStub(values: MixpanelFlagValues(minLevel: "error"))
        let provider = MixpanelFlagsConfigProvider(client: stub, base: base)

        var iterator = await provider.configurations().makeAsyncIterator()

        #expect(await iterator.next()?.minimumLevel == .info)
    }

    @Test("refresh가 새 값을 구독자에게 방출한다")
    func broadcastsOnRefresh() async {
        let stub = FlagsClientStub(values: MixpanelFlagValues(samplingRate: 1.0))
        let provider = MixpanelFlagsConfigProvider(client: stub)
        var iterator = await provider.configurations().makeAsyncIterator()
        _ = await iterator.next()

        await stub.replace(with: MixpanelFlagValues(samplingRate: 0.25))
        await provider.refresh()

        #expect(await iterator.next()?.defaultPolicy?.sampleRate == 0.25)
    }

    @Test("false인 벤더 flag만 disabled 목록에 넣는다")
    func mapsDisabledDestinations() async {
        let stub = FlagsClientStub(values: MixpanelFlagValues(
            isCrashlyticsEnabled: true,
            isAnalyticsEnabled: false,
            isPerformanceEnabled: false
        ))
        let provider = MixpanelFlagsConfigProvider(client: stub)

        await provider.refresh()
        var iterator = await provider.configurations().makeAsyncIterator()
        let disabled = await iterator.next()?.disabledDestinationIDs ?? []

        #expect(disabled.contains("firebase.analytics"))
        #expect(disabled.contains("mixpanel.analytics"))
        #expect(disabled.contains("firebase.performance"))
        #expect(!disabled.contains("firebase.crashlytics"))
    }

    /// 원격에 flag가 없다는 것이 강제 비활성으로 해석되면 안 된다.
    @Test("flag가 없으면 벤더 슬롯을 건드리지 않는다")
    func absentFlagKeepsSlotEnabled() async {
        let stub = FlagsClientStub(values: MixpanelFlagValues(minLevel: "debug"))
        let provider = MixpanelFlagsConfigProvider(client: stub)

        await provider.refresh()
        var iterator = await provider.configurations().makeAsyncIterator()

        #expect(await iterator.next()?.disabledDestinationIDs.isEmpty == true)
    }

    @Test("load 실패 시 마지막 성공 값을 유지한다")
    func keepsLastGoodValuesOnFailure() async {
        let stub = FlagsClientStub(values: MixpanelFlagValues(minLevel: "error"))
        let provider = MixpanelFlagsConfigProvider(client: stub)
        await provider.refresh()

        await stub.replace(with: nil)
        let refreshed = await provider.refresh()

        #expect(refreshed == false)
        #expect(await provider.snapshot().minLevel == "error")
    }

    @Test("rate limit 0은 제한 없음으로 해석한다")
    func zeroRateLimitMeansNoLimit() async {
        let stub = FlagsClientStub(values: MixpanelFlagValues(rateLimitPerMinute: 0))
        let provider = MixpanelFlagsConfigProvider(client: stub)

        await provider.refresh()
        var iterator = await provider.configurations().makeAsyncIterator()

        #expect(await iterator.next()?.defaultPolicy?.rateLimit == nil)
    }

    /// 콘솔 payload 에디터는 JSON처럼 보이지만 입력 텍스트를 그대로 문자열로 저장한다(실측).
    @Test("문자열로 내려온 payload를 타입에 맞게 파싱한다")
    func parsesStringPayloads() {
        let variants: [String: MixpanelFlagVariant] = [
            "tracekit_min_level": MixpanelFlagVariant(key: "Config Key", value: "\"warning\""),
            "tracekit_sampling_rate": MixpanelFlagVariant(key: "Config Key", value: "\"0.5\""),
            "tracekit_rate_limit_per_minute": MixpanelFlagVariant(key: "Config Key", value: "60"),
            "tracekit_enable_analytics": MixpanelFlagVariant(key: "Config Key", value: "\"false\""),
        ]

        let values = LiveMixpanelFlagsClient.values(from: variants)

        #expect(values.minLevel == "warning")
        #expect(values.samplingRate == 0.5)
        #expect(values.rateLimitPerMinute == 60)
        #expect(values.isAnalyticsEnabled == false)
    }

    /// 제어 평면 슬롯은 하나뿐이므로 Firebase가 있으면 양보한다.
    @Test("Firebase가 구성되면 실행 인자 없이는 Mixpanel 제어 평면을 쓰지 않는다")
    @MainActor
    func yieldsControlPlaneToFirebase() {
        #expect(TraceKitSetup.usesMixpanelControlPlane(firebaseReady: true, arguments: []) == false)
        #expect(TraceKitSetup.usesMixpanelControlPlane(firebaseReady: false, arguments: []) == true)
        #expect(TraceKitSetup.usesMixpanelControlPlane(
            firebaseReady: true,
            arguments: ["-TraceKitControlPlaneMixpanel"]
        ) == true)
    }
}
