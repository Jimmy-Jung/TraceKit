// TraceKitStaticAPITests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

/// 공유 인스턴스(`TraceKit._shared`)와 전역 필터 스냅샷을 만지는 테스트 묶음
///
/// `.serialized`는 **해당 스위트의 자손**만 직렬화하므로, 공유 상태를 건드리는
/// 스위트들은 하나의 부모 아래 모아야 서로 간섭하지 않는다.
@Suite("공유 인스턴스 계약", .serialized)
struct SharedInstanceContractTests {
    @Suite("정적 API 표면 — 전 채널 위임", .serialized)
    struct TraceKitStaticAPITests {
        /// 전 채널을 받는 공유 인스턴스를 만든다.
        private func makeSharedSpy() async -> SpyMultiChannelDestination {
            await TraceKit.resetShared()

            let spy = SpyMultiChannelDestination()
            _ = await TraceKitBuilder()
                .addLogDestination(spy)
                .addErrorDestination(spy)
                .addAnalyticsDestination(spy)
                .addPerformanceDestination(spy)
                .addUserContextDestination(spy)
                .addDiagnosticDestination(spy)
                .buildAsShared()
            return spy
        }

        @Test("레벨별 정적 로그가 모두 전달된다")
        func staticLevelHelpersDeliverMessages() async {
            let spy = await makeSharedSpy()

            await TraceKit.verbose("v")
            await TraceKit.debug("d")
            await TraceKit.info("i")
            await TraceKit.warning("w")
            await TraceKit.error("e")
            await TraceKit.fatal("f")
            await TraceKit.log(level: .info, "direct")
            await TraceKit.flush()

            #expect(await spy.received == [
                .log("v"), .log("d"), .log("i"), .log("w"), .log("e"), .log("f"), .log("direct"),
                .flush,
            ])

            await TraceKit.resetShared()
        }

        @Test("에러·이벤트·화면·사용자·진단 정적 API가 각 채널로 간다")
        func staticSemanticAPIsRouteToChannels() async {
            let spy = await makeSharedSpy()

            await TraceKit.setUser(id: "user-1", attributes: ["tier": .string("pro")])
            await TraceKit.trackScreen("Cart", contextID: TraceContextID("scene-A"))
            await TraceKit.track("checkout_button_tap", contextID: TraceContextID("scene-A"))
            await TraceKit.record(TestPaymentError.timeout, category: "Payment")
            await TraceKit.record(
                TraceDiagnostic(id: "hang-1", kind: .hang, occurredAt: Date())
            )
            await TraceKit.flush()

            let received = await spy.received
            #expect(received.contains(.userContext("user-1")))
            #expect(received.contains(.screen("Cart")))
            #expect(received.contains(.event("checkout_button_tap")))
            #expect(received.contains(.error(String(reflecting: TestPaymentError.self))))
            #expect(received.contains(.diagnostic("hang-1")))

            await TraceKit.resetShared()
        }

        @Test("정적 measure가 스팬 lifecycle을 전달한다")
        func staticMeasureDeliversSpanLifecycle() async {
            let spy = await makeSharedSpy()

            let result = await TraceKit.measure(name: "checkout") { 7 }
            await TraceKit.flush()

            #expect(result == 7)

            let received = await spy.received
            let started = received.compactMap { item -> UUID? in
                if case let .spanStarted(id) = item { return id }
                return nil
            }
            let ended = received.compactMap { item -> UUID? in
                if case let .spanEnded(id) = item { return id }
                return nil
            }
            #expect(started == ended)
            #expect(started.count == 1)

            await TraceKit.resetShared()
        }

        @Test("정적 수동 스팬이 start/end 한 쌍을 전달한다")
        func staticManualSpanDeliversPair() async {
            let spy = await makeSharedSpy()

            let started = await TraceKit.startSpan(name: "manual", category: "Payment")
            await TraceKit.endSpan(started, status: .failure)
            await TraceKit.flush()

            let received = await spy.received
            #expect(received.contains(.spanStarted(started.id)))
            #expect(received.contains(.spanEnded(started.id)))

            await TraceKit.resetShared()
        }

        @Test("공유 인스턴스가 없으면 수동 스팬은 값만 돌려주고 전달하지 않는다")
        func staticManualSpanIsInertWithoutSharedInstance() async {
            await TraceKit.resetShared()

            let started = await TraceKit.startSpan(name: "manual")
            await TraceKit.endSpan(started)

            #expect(started.name == "manual")
        }

        @Test("정적 configure는 검증 결과를 반환한다")
        func staticConfigureReportsValidationResult() async {
            _ = await makeSharedSpy()

            #expect(await TraceKit.configure(TraceRuntimeConfiguration(minimumLevel: .warning)))
            #expect(!(await TraceKit.configure(
                TraceRuntimeConfiguration(enabledDestinationIDs: ["unknown"])
            )))

            await TraceKit.resetShared()
        }

        @Test("공유 인스턴스가 없으면 운영 API가 안전하게 무시된다")
        func operationalAPIsAreSafeWithoutSharedInstance() async {
            await TraceKit.resetShared()

            await TraceKit.installSignalHandlers()
            await TraceKit.flush()
            await TraceKit.clearCrashLogs()

            #expect(await TraceKit.recoverCrashLogs() == nil)
            #expect(!(await TraceKit.configure(.default)))
        }

        @Test("초기화 전 에러·화면·진단 호출도 재생된다")
        func replaysEverySemanticOperation() async {
            await TraceKit.resetShared()

            await TraceKit.record(TestStorageError.corrupted, category: "Persistence")
            await TraceKit.trackScreen("Splash", contextID: TraceContextID("scene-A"))
            await TraceKit.setUser(id: "user-2")
            await TraceKit.record(TraceDiagnostic(id: "crash-1", kind: .crash, occurredAt: Date()))

            let spy = SpyMultiChannelDestination()
            _ = await TraceKitBuilder()
                .addLogDestination(spy)
                .addErrorDestination(spy)
                .addAnalyticsDestination(spy)
                .addUserContextDestination(spy)
                .addDiagnosticDestination(spy)
                .buildAsShared()
            await TraceKit.flush()

            let received = await spy.received
            #expect(received.contains(.error(String(reflecting: TestStorageError.self))))
            #expect(received.contains(.screen("Splash")))
            #expect(received.contains(.userContext("user-2")))
            #expect(received.contains(.diagnostic("crash-1")))

            await TraceKit.resetShared()
        }

        @Test("pending 버퍼는 상한을 넘으면 오래된 항목을 버린다")
        func pendingBufferDropsOldestBeyondCapacity() async {
            let buffer = PendingSignalBuffer(capacity: 2)

            for index in 0 ..< 5 {
                await buffer.append(.log(makeTestMessage(message: "m\(index)")))
            }

            let (operations, droppedCount) = await buffer.drain()
            #expect(operations.count == 2)
            #expect(droppedCount == 3)
            #expect(await buffer.count == 0)
        }
    }

    @Suite("정적 API 공유 인스턴스", .serialized)
    struct TraceKitSharedInstanceTests {
        @Test("초기화 전 호출이 build 시점에 원래 순서로 재생된다")
        func replaysPendingOperationsInOrder() async throws {
            await TraceKit.resetShared()
                // buildAsShared() 이전 호출 — 빈 인스턴스로 버려지지 않는다.
            await TraceKit.info("초기화 전 1", category: "Extension")
            await TraceKit.info("초기화 전 2", category: "Extension")
            await TraceKit.track("pending_event")

            let logSpy = SpyLogDestination()
            let analyticsSpy = SpyAnalyticsDestination()
            let kit = await TraceKitBuilder()
                .addLogDestination(logSpy)
                .addAnalyticsDestination(analyticsSpy)
                .buildAsShared()

            await kit.flush()

            let messages = await logSpy.messages.filter { $0.category == "Extension" }
            #expect(messages.map(\.message) == ["초기화 전 1", "초기화 전 2"])
            #expect(await analyticsSpy.events.map(\.name) == ["pending_event"])

            await TraceKit.resetShared()
        }

        @Test("정적 API가 조기 필터로 메시지 평가를 건너뛴다 (H-4)")
        func staticAPISkipsMessageEvaluation() async {
            await TraceKit.resetShared()

            let counter = EvaluationCounter()
            let logSpy = SpyLogDestination()
            _ = await TraceKitBuilder()
                .addLogDestination(logSpy)
                .withConfiguration(TraceRuntimeConfiguration(minimumLevel: .error))
                .buildAsShared()

            await TraceKit.verbose(counter.evaluate())
            #expect(counter.count == 0)

            await TraceKit.error(counter.evaluate())
            #expect(counter.count == 1)

            await TraceKit.resetShared()
        }

        @Test("isConfigured가 공유 인스턴스 상태를 반영한다")
        func reportsConfigurationState() async {
            await TraceKit.resetShared()
            #expect(!(await TraceKit.isConfigured))

            _ = await TraceKitBuilder()
                .addLogDestination(SpyLogDestination())
                .buildAsShared()
            #expect(await TraceKit.isConfigured)

            await TraceKit.resetShared()
            #expect(!(await TraceKit.isConfigured))
        }

        @Test("공유 인스턴스가 없으면 measure는 계측 없이 블록만 실행한다")
        func measureRunsOperationWithoutSharedInstance() async {
            await TraceKit.resetShared()

            let result = await TraceKit.measure(name: "no-op") { 7 }
            #expect(result == 7)
        }
    }
}

@Suite("값 타입 보조 API")
struct TraceValueTypeTests {
    @Test("TraceContextID는 두 이니셜라이저와 설명을 제공한다")
    func contextIDInitializers() {
        let byLabel = TraceContextID("scene-A")
        let byRawValue = TraceContextID(rawValue: "scene-A")

        #expect(byLabel == byRawValue)
        #expect(byLabel.description == "scene-A")
        #expect(byLabel.rawValue == "scene-A")
    }

    @Test("TracePrivacyPolicy는 sanitizer만 교체한 사본을 만든다")
    func privacyPolicyReplacesSanitizerOnly() {
        let original = TracePrivacyPolicy(
            allowedMetadataKeys: ["screen"],
            allowsUserIdentifier: false,
            allowsPersistence: false,
            allowedErrorTypeNames: ["A"],
            unknownErrorPolicy: .drop
        )

        let replaced = original.with(sanitizer: nil)

        #expect(replaced.allowedMetadataKeys == ["screen"])
        #expect(!replaced.allowsUserIdentifier)
        #expect(!replaced.allowsPersistence)
        #expect(replaced.allowedErrorTypeNames == ["A"])
        #expect(replaced.unknownErrorPolicy == .drop)
        #expect(replaced.sanitizer == nil)
    }

    @Test("프리셋 정책")
    func privacyPolicyPresets() {
        #expect(TracePrivacyPolicy.default.sanitizer != nil)
        #expect(TracePrivacyPolicy.disabled.sanitizer == nil)
    }

    @Test("RateLimit 헬퍼가 올바른 간격을 만든다")
    func rateLimitHelpers() {
        #expect(RateLimit.perSecond(5) == RateLimit(maxCount: 5, interval: 1))
        #expect(RateLimit.perMinute(60) == RateLimit(maxCount: 60, interval: 60))
        #expect(RateLimit.perHour(1000) == RateLimit(maxCount: 1000, interval: 3600))
    }

    @Test("TraceLogBufferingPolicy 유효성")
    func bufferingPolicyValidity() {
        #expect(TraceLogBufferingPolicy.immediate.isValid)
        #expect(TraceLogBufferingPolicy.bounded(maxCount: 1, flushEvery: 0).isValid)
        #expect(!TraceLogBufferingPolicy.bounded(maxCount: 0, flushEvery: 1).isValid)
        #expect(!TraceLogBufferingPolicy.bounded(maxCount: 1, flushEvery: -1).isValid)
    }

    @Test("TraceSignal이 채널과 레벨을 올바르게 보고한다")
    func signalReportsChannelAndLevel() {
        #expect(TraceSignal.log(makeTestMessage(level: .warning)).channel == .log)
        #expect(TraceSignal.log(makeTestMessage(level: .warning)).level == .warning)
        #expect(TraceSignal.error(TraceError(error: TestPaymentError.timeout, severity: .fatal)).channel == .error)
        #expect(TraceSignal.error(TraceError(error: TestPaymentError.timeout, severity: .fatal)).level == .fatal)
        #expect(TraceSignal.event(TraceEvent(name: "e")).channel == .analytics)
        #expect(TraceSignal.event(TraceEvent(name: "e")).level == nil)
        #expect(TraceSignal.screenView(TraceScreenView(contextID: nil, name: "s")).channel == .analytics)
        #expect(TraceSignal.spanStarted(TraceSpanStarted(name: "s")).channel == .performance)
        #expect(TraceSignal.spanEnded(TraceSpanEnded(id: UUID(), status: .success)).channel == .performance)
        #expect(TraceSignal.userContext(nil).channel == .userContext)
        #expect(
            TraceSignal.diagnostic(
                TraceDiagnostic(id: "d", kind: .cpuException, occurredAt: Date())
            ).channel == .diagnostic
        )
    }

    @Test("TraceRedactedError는 타입 이름만 보존한다")
    func redactedErrorKeepsTypeNameOnly() {
        let redacted = TraceRedactedError(originalTypeName: "MyModule.SecretError")
        #expect(redacted.description == "TraceRedactedError(MyModule.SecretError)")
    }

    @Test("빌더 오류 설명")
    func builderErrorDescriptions() {
        #expect(
            TraceBuilderError.duplicateRegistration(identifier: "x", channel: .log).description
                == "destination identifier 'x'가 log 채널에 중복 등록되었습니다"
        )
        #expect(TraceBuilderError.noDestinations.description == "등록된 destination이 없습니다")
    }
}
