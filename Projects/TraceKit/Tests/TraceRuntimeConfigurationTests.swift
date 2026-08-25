// TraceRuntimeConfigurationTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TraceRuntimeConfiguration — 원격 값 검증 (M-1, DoD 10)")
struct TraceRuntimeConfigurationTests {
    private let registered: Set<String> = ["console", "file", "sentry"]

    @Test("정상 설정은 활성 목적지를 정규화해 통과한다")
    func normalizesEnabledDestinations() throws {
        let configuration = TraceRuntimeConfiguration(
            minimumLevel: .info,
            disabledDestinationIDs: ["file"]
        )

        let normalized = try configuration.validated(againstRegistered: registered).get()

        #expect(normalized.enabledDestinationIDs == ["console", "sentry"])
        #expect(normalized.disabledDestinationIDs.isEmpty)
    }

    @Test("범위 밖 sampleRate는 거부한다", arguments: [-0.1, 1.1])
    func rejectsOutOfRangeSampleRate(rate: Double) {
        let configuration = TraceRuntimeConfiguration(
            destinationPolicies: ["console": DestinationPolicy(sampleRate: rate)]
        )

        #expect(
            configuration.validated(againstRegistered: registered)
                == .failure(.invalidPolicy(destinationID: "console"))
        )
    }

    @Test("음수·0 rate limit은 거부한다", arguments: [
        RateLimit(maxCount: 0, interval: 60),
        RateLimit(maxCount: 10, interval: 0),
        RateLimit(maxCount: -1, interval: 60),
    ])
    func rejectsInvalidRateLimit(rateLimit: RateLimit) {
        let configuration = TraceRuntimeConfiguration(
            destinationPolicies: ["console": DestinationPolicy(rateLimit: rateLimit)]
        )

        #expect(
            configuration.validated(againstRegistered: registered)
                == .failure(.invalidPolicy(destinationID: "console"))
        )
    }

    @Test("미등록 destination identifier는 거부한다")
    func rejectsUnknownDestinationIdentifier() {
        let byPolicy = TraceRuntimeConfiguration(
            destinationPolicies: ["mixpanel": DestinationPolicy()]
        )
        #expect(
            byPolicy.validated(againstRegistered: registered)
                == .failure(.unknownDestinationID("mixpanel"))
        )

        let byEnabled = TraceRuntimeConfiguration(enabledDestinationIDs: ["datadog"])
        #expect(
            byEnabled.validated(againstRegistered: registered)
                == .failure(.unknownDestinationID("datadog"))
        )

        // disabled 목록의 미등록 ID는 무해하므로 거부하지 않고 걸러낸다 (리뷰 H1).
        let byDisabled = TraceRuntimeConfiguration(disabledDestinationIDs: ["bugsnag"])
        let normalized = try? byDisabled.validated(againstRegistered: registered).get()
        #expect(normalized?.enabledDestinationIDs == registered)
    }

    @Test("stale disable 플래그가 나머지 설정을 유실시키지 않는다 (리뷰 H1 회귀)")
    func staleDisableFlagDoesNotVoidRestOfConfig() async throws {
        // 데모 시나리오: console 미등록 상태에서 "-disableConsole -logLevel ERROR"
        let parsed = try #require(LaunchArgumentParser.parse(
            from: ["app", "-disableConsole", "-logLevel", "ERROR"],
            base: .debug
        ))

        let spy = SpyLogDestination(identifier: "oslog")
        let kit = await TraceKitBuilder()
            .addLogDestination(spy)
            .withConfiguration(parsed)
            .build()

        let applied = await kit.runtimeConfiguration
        #expect(applied.minimumLevel == .error)            // -logLevel 유지
        #expect(applied.enabledDestinationIDs == ["oslog"]) // 미등록 "console"은 걸러짐
    }

    @Test("유효하지 않은 defaultPolicy도 거부한다")
    func rejectsInvalidDefaultPolicy() {
        let configuration = TraceRuntimeConfiguration(
            defaultPolicy: DestinationPolicy(sampleRate: 2.0)
        )

        #expect(
            configuration.validated(againstRegistered: registered)
                == .failure(.invalidPolicy(destinationID: nil))
        )
    }

    @Test("유효하지 않은 로그 버퍼링은 거부한다")
    func rejectsInvalidLogBuffering() {
        let configuration = TraceRuntimeConfiguration(
            logBuffering: .bounded(maxCount: 0, flushEvery: 5)
        )

        #expect(
            configuration.validated(againstRegistered: registered) == .failure(.invalidLogBuffering)
        )
    }

    @Test("정책 값은 clamp되지 않고 원본이 보존된다")
    func policyPreservesRawValuesForValidation() {
        let policy = DestinationPolicy(sampleRate: 1.5)

        #expect(policy.sampleRate == 1.5)
        #expect(!policy.isValid)
    }

    @Test("프리셋 기본값")
    func presets() {
        #expect(TraceRuntimeConfiguration.default.minimumLevel == .verbose)
        #expect(TraceRuntimeConfiguration.debug.minimumLevel == .verbose)
        #expect(TraceRuntimeConfiguration.production.minimumLevel == .info)
        #expect(TraceRuntimeConfiguration.production.defaultPolicy?.sampleRate == 0.1)
    }

    @Test("오류 설명은 민감 값 없이 identifier만 담는다")
    func errorDescriptionsCarryNoSensitiveValues() {
        #expect(
            TraceConfigurationError.unknownDestinationID("x").description
                == "등록되지 않은 destination identifier: x"
        )
        #expect(
            TraceConfigurationError.invalidPolicy(destinationID: nil).description
                == "유효하지 않은 destination policy: default"
        )
        #expect(TraceConfigurationError.invalidLogBuffering.description == "유효하지 않은 로그 버퍼링 설정")
    }
}
