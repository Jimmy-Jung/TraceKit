// TraceKitIntegrationTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TraceKit 통합 — 시멘틱 채널 파이프라인")
struct TraceKitIntegrationTests {
    // MARK: - 시멘틱 보존 (C-1, DoD 3)

    @Test("에러가 동적 타입을 보존한 채 전달된다")
    func preservesErrorDynamicType() async throws {
        let errorSpy = SpyErrorDestination()
        let kit = await TraceKitBuilder()
            .addErrorDestination(errorSpy, policy: DestinationPolicy(minimumLevel: .warning))
            .build()

        await kit.record(
            TestPaymentError.declined(code: 51),
            severity: .error,
            category: "Payment",
            metadata: ["amount": .int(9900)]
        )
        await kit.flush()

        let recorded = try #require(await errorSpy.recorded.first)
        #expect(recorded.error as? TestPaymentError == .declined(code: 51))
        #expect(recorded.category == "Payment")
        #expect(recorded.metadata["amount"] == .int(9900))
    }

    @Test("서로 다른 error 타입은 서로 다른 타입 이름으로 구분된다")
    func distinctErrorTypesStayDistinct() async {
        let errorSpy = SpyErrorDestination()
        let kit = await TraceKitBuilder().addErrorDestination(errorSpy).build()

        await kit.record(TestPaymentError.timeout)
        await kit.record(TestStorageError.corrupted, severity: .fatal)
        await kit.flush()

        let typeNames = await errorSpy.recorded.map(\.errorTypeName)
        #expect(Set(typeNames).count == 2)
        #expect(await errorSpy.recorded.map(\.severity) == [.error, .fatal])
    }

    // MARK: - 사용자 컨텍스트 (M-3)

    @Test("사용자 컨텍스트는 변경 시점에만 동기화된다")
    func syncsUserContextOnlyOnChange() async {
        let multiSpy = SpyMultiChannelDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(multiSpy)
            .addUserContextDestination(multiSpy)
            .build()

        await kit.setUser(id: "user-123", attributes: ["tier": .string("pro")])
        await kit.info("로그 1")
        await kit.info("로그 2")
        await kit.info("로그 3")
        await kit.flush()

        let userContextEvents = await multiSpy.received.filter {
            if case .userContext = $0 { return true }
            return false
        }
        #expect(userContextEvents.count == 1)
    }

    @Test("속성만 갱신하는 setUser(id: nil)는 기존 userId를 유지한다 (리뷰 H3 회귀)")
    func attributeOnlyUpdatePreservesUserId() async throws {
        let userSpy = SpyUserContextDestination()
        let kit = await TraceKitBuilder().addUserContextDestination(userSpy).build()

        await kit.setUser(id: "user-123", attributes: ["tier": .string("pro")])
        await kit.setUser(id: nil, attributes: ["tier": .string("vip")])
        await kit.flush()

        let contexts = await userSpy.contexts
        #expect(contexts.count == 2)
        #expect(contexts[1]?.userId == "user-123")                      // id 유지
        #expect(contexts[1]?.customAttributes["tier"] == .string("vip")) // 속성 갱신
    }

    @Test("다른 userId로 전환하면 이전 사용자 속성을 계승하지 않는다")
    func accountSwitchClearsPreviousAttributes() async {
        let userSpy = SpyUserContextDestination()
        let kit = await TraceKitBuilder().addUserContextDestination(userSpy).build()

        await kit.setUser(id: "user-1", attributes: ["plan": .string("pro")])
        await kit.setUser(id: "user-2", attributes: ["locale": .string("ko")])
        await kit.flush()

        let contexts = await userSpy.contexts
        #expect(contexts.count == 2)
        #expect(contexts[1]?.userId == "user-2")
        #expect(contexts[1]?.customAttributes == ["locale": .string("ko")])
    }

    @Test("로그아웃은 provider가 들고 있는 userId도 로컬에서 지운다 (리뷰 L3 회귀)")
    func logoutClearsProviderHeldUserId() async throws {
        // provider가 자체 userId 상태를 가진 시나리오
        struct StubProvider: UserContextProvider {
            func currentContext() async -> UserContext {
                UserContext.minimal(userId: "stale-user", sessionId: "session-1")
            }
        }

        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withContextProvider(StubProvider())
            .withPrivacyPolicy(.disabled)
            .build()

        await kit.setUser(id: nil)          // 로그아웃
        await kit.info("로그아웃 후 로그")
        await kit.flush()

        let message = try #require(await logSpy.messages.first)
        #expect(message.userContext?.userId == nil)              // stale id 미부착
        #expect(message.userContext?.sessionId == "session-1")   // 세션 키는 유지
    }

    @Test("로그아웃은 nil 컨텍스트를 전파한다")
    func logoutPropagatesNilContext() async {
        let userSpy = SpyUserContextDestination()
        let kit = await TraceKitBuilder().addUserContextDestination(userSpy).build()

        await kit.setUser(id: "user-123")
        await kit.setUser(id: nil)
        await kit.flush()

        let contexts = await userSpy.contexts
        #expect(contexts.count == 2)
        #expect(contexts[0]?.userId == "user-123")
        #expect(contexts[1] == nil)
    }

    @Test("비활성 목적지를 다시 켜면 그동안 변경된 사용자 컨텍스트를 먼저 동기화한다")
    func reenabledDestinationReceivesLatestUserContextBeforeAnalytics() async {
        let destination = SpyMultiChannelDestination(identifier: "mixpanel.analytics")
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(destination)
            .addUserContextDestination(destination)
            .build()

        await kit.setUser(id: "user-A")
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
        await kit.setUser(id: "user-B")
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: [destination.identifier]))
        await kit.track("checkout_completed")
        await kit.flush()

        #expect(await destination.received == [
            .userContext("user-A"),
            .userContext("user-B"),
            .event("checkout_completed"),
        ])
    }

    @Test("비활성 중 로그아웃했다면 재활성화 시 nil 컨텍스트를 먼저 동기화한다")
    func reenabledDestinationReceivesLogoutContext() async {
        let destination = SpyUserContextDestination(identifier: "mixpanel.analytics")
        let kit = await TraceKitBuilder()
            .addUserContextDestination(destination)
            .build()

        await kit.setUser(id: "user-A")
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
        await kit.setUser(id: nil)
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: [destination.identifier]))
        await kit.flush()

        let contexts = await destination.contexts
        #expect(contexts.count == 2)
        #expect(contexts[0]?.userId == "user-A")
        #expect(contexts[1] == nil)
    }

    @Test("provider가 있는 로그아웃도 재활성화 시 nil 컨텍스트로 동기화한다")
    func reenabledDestinationReceivesProviderLogoutContext() async {
        struct StubProvider: UserContextProvider {
            func currentContext() async -> UserContext {
                .minimal(userId: "provider-user", sessionId: "session-1")
            }
        }

        let destination = SpyUserContextDestination(identifier: "mixpanel.analytics")
        let kit = await TraceKitBuilder()
            .addUserContextDestination(destination)
            .withContextProvider(StubProvider())
            .withPrivacyPolicy(.disabled)
            .build()

        await kit.setUser(id: "user-A")
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
        await kit.setUser(id: nil)
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: [destination.identifier]))
        await kit.flush()

        let contexts = await destination.contexts
        #expect(contexts.count == 2)
        #expect(contexts[0]?.userId == "user-A")
        #expect(contexts[1] == nil)
    }

    @Test("provider 조회 중 변경된 최신 사용자 컨텍스트를 오래된 응답으로 덮어쓰지 않는다")
    func providerResponseDoesNotOverwriteNewerUserContext() async {
        let provider = SuspendedUserContextProvider()
        let destination = SpyMultiChannelDestination(identifier: "mixpanel.analytics")
        let kit = await TraceKitBuilder()
            .addAnalyticsDestination(destination)
            .addUserContextDestination(destination)
            .withContextProvider(provider)
            .withPrivacyPolicy(.disabled)
            .build()

        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
        async let configured = kit.configure(
            TraceRuntimeConfiguration(enabledDestinationIDs: [destination.identifier])
        )

        await provider.waitUntilFirstRequestStarts()
        await kit.setUser(id: "user-B")
        await provider.resumeFirstRequest(with: .minimal(userId: "stale-user"))
        #expect(await configured)

        await kit.track("checkout_completed")
        await kit.flush()

        #expect(await destination.received == [
            .userContext("user-B"),
            .event("checkout_completed"),
        ])
    }

    @Test("먼저 시작한 로그인은 나중 로그아웃을 덮어쓰지 않는다")
    func suspendedLoginDoesNotOverwriteNewerLogout() async {
        let provider = SuspendedUserContextProvider()
        let destination = SpyUserContextDestination()
        let kit = await TraceKitBuilder()
            .addUserContextDestination(destination)
            .withContextProvider(provider)
            .withPrivacyPolicy(.disabled)
            .build()

        async let staleLogin: Void = kit.setUser(id: "user-A")
        await provider.waitUntilFirstRequestStarts()
        await kit.setUser(id: nil)
        await provider.resumeFirstRequest(with: .minimal(userId: "provider-user"))
        await staleLogin
        await kit.flush()

        let contexts = await destination.contexts
        #expect(contexts.count == 1)
        #expect(contexts[0] == nil)
        #expect(await kit.currentUserContext?.userId == nil)
    }

    @Test("먼저 시작한 계정 변경은 나중 계정 변경을 덮어쓰지 않는다")
    func suspendedAccountSwitchDoesNotOverwriteNewerAccount() async {
        let provider = SuspendedUserContextProvider()
        let destination = SpyUserContextDestination()
        let kit = await TraceKitBuilder()
            .addUserContextDestination(destination)
            .withContextProvider(provider)
            .withPrivacyPolicy(.disabled)
            .build()

        async let staleSwitch: Void = kit.setUser(id: "user-A")
        await provider.waitUntilFirstRequestStarts()
        await kit.setUser(id: "user-B")
        await provider.resumeFirstRequest(with: .minimal(userId: "provider-user"))
        await staleSwitch
        await kit.flush()

        let contexts = await destination.contexts
        #expect(contexts.count == 1)
        #expect(contexts[0]?.userId == "user-B")
        #expect(await kit.currentUserContext?.userId == "user-B")
    }

    @Test("익명 사용자 속성은 destination 재활성화 후에도 컨텍스트로 복구한다")
    func reenabledDestinationPreservesAnonymousAttributes() async {
        let destination = SpyUserContextDestination(identifier: "mixpanel.analytics")
        let kit = await TraceKitBuilder()
            .addUserContextDestination(destination)
            .withPrivacyPolicy(.disabled)
            .build()

        await kit.setUser(id: nil, attributes: ["plan": .string("guest")])
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: [destination.identifier]))
        await kit.flush()

        let contexts = await destination.contexts
        #expect(contexts.count == 2)
        #expect(contexts[0]?.userId == nil)
        #expect(contexts[1]?.userId == nil)
        #expect(contexts[1]?.customAttributes["plan"] == .string("guest"))
    }

    @Test("재활성화와 동시 이벤트에서도 새 사용자 동기화가 이벤트보다 앞선다")
    func concurrentReenableNeverDeliversAnalyticsBeforeUserContext() async {
        for iteration in 0 ..< 25 {
            let destination = SpyMultiChannelDestination(identifier: "mixpanel.analytics")
            let kit = await TraceKitBuilder()
                .addAnalyticsDestination(destination)
                .addUserContextDestination(destination)
                .build()

            await kit.setUser(id: "user-A")
            await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
            await kit.setUser(id: "user-B")

            async let configured = kit.configure(
                TraceRuntimeConfiguration(enabledDestinationIDs: [destination.identifier])
            )
            async let tracked: Void = kit.track("checkout_\(iteration)")
            _ = await (configured, tracked)
            await kit.flush()

            let received = await destination.received
            guard let eventIndex = received.firstIndex(of: .event("checkout_\(iteration)")) else {
                continue
            }
            let userIndex = received.firstIndex(of: .userContext("user-B"))
            #expect(userIndex != nil)
            if let userIndex {
                #expect(userIndex < eventIndex)
            }
        }
    }

    @Test("destination별 순서: user context → screen breadcrumb → error (원칙 9, DoD 7)")
    func preservesCausalOrderPerDestination() async {
        let multiSpy = SpyMultiChannelDestination(delayNanoseconds: 1_000_000)
        let kit = await TraceKitBuilder()
            .addLogDestination(multiSpy)
            .addErrorDestination(multiSpy)
            .addAnalyticsDestination(multiSpy)
            .addUserContextDestination(multiSpy)
            .build()

        let contextID = TraceContextID("scene-A")
        await kit.setUser(id: "user-123")
        await kit.trackScreen("Cart", contextID: contextID)
        await kit.record(TestPaymentError.timeout, contextID: contextID)
        await kit.flush()

        let received = await multiSpy.received
        guard
            let userIndex = received.firstIndex(of: .userContext("user-123")),
            let screenIndex = received.firstIndex(of: .screen("Cart")),
            let errorIndex = received.firstIndex(
                of: .error(String(reflecting: TestPaymentError.self))
            )
        else {
            Issue.record("세 시그널이 모두 도달하지 않았습니다: \(received)")
            return
        }

        #expect(userIndex < screenIndex)
        #expect(screenIndex < errorIndex)
    }

    // MARK: - 조기 필터 (H-4)

    @Test("레벨 미달이면 @autoclosure 메시지를 평가하지 않는다")
    func doesNotEvaluateMessageBelowMinimumLevel() async {
        let counter = EvaluationCounter()
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withConfiguration(TraceRuntimeConfiguration(minimumLevel: .error))
            .build()

        await kit.verbose(counter.evaluate())
        await kit.debug(counter.evaluate())
        await kit.flush()
        #expect(counter.count == 0)

        await kit.error(counter.evaluate())
        await kit.flush()
        #expect(counter.count == 1)
    }

    @Test("카테고리 필터에서 탈락해도 메시지를 평가하지 않는다")
    func doesNotEvaluateMessageOutsideEnabledCategories() async {
        let counter = EvaluationCounter()
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withConfiguration(TraceRuntimeConfiguration(enabledCategories: ["Network"]))
            .build()

        await kit.info(counter.evaluate(), category: "Payment")
        await kit.flush()
        #expect(counter.count == 0)

        await kit.info(counter.evaluate(), category: "Network")
        await kit.flush()
        #expect(counter.count == 1)
    }

    // MARK: - 개인정보 경계 (DoD 8)

    @Test("민감 값이 목적지와 크래시 스냅샷 양쪽에 남지 않는다")
    func sensitiveValuesReachNeitherDestinationNorDisk() async throws {
        let logSpy = SpyLogDestination()
        let storageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tracekit-privacy-\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: storageURL)
        defer {
            try? FileManager.default.removeItem(at: storageURL)
        }

        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withCrashPreserver(preserver)
            .build()

        await kit.info("연락처: user@example.com")
        await kit.flush()

        let delivered = try #require(await logSpy.messages.first)
        #expect(!delivered.message.contains("user@example.com"))

        let persisted = try #require(await preserver.currentLogs().first)
        #expect(!persisted.message.contains("user@example.com"))

        await preserver.cleanup()
    }

    @Test("allowsPersistence가 false면 디스크 스냅샷을 남기지 않는다")
    func skipsPersistenceWhenDisallowed() async {
        let storageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tracekit-nopersist-\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: storageURL)
        defer { try? FileManager.default.removeItem(at: storageURL) }

        let kit = await TraceKitBuilder()
            .addLogDestination(SpyLogDestination())
            .withCrashPreserver(preserver)
            .withPrivacyPolicy(TracePrivacyPolicy(allowsPersistence: false))
            .build()

        await kit.info("보존되면 안 되는 로그")
        await kit.flush()

        #expect(await preserver.currentLogs().isEmpty)
        await preserver.cleanup()
    }

    // MARK: - 벤더 교체 (DoD 2)

    @Test("계측 호출부 수정 없이 크래시 슬롯 어댑터만 교체된다")
    func swapsErrorSlotWithoutTouchingCallSites() async {
        // 호출부는 두 구성에서 동일하다.
        func instrument(_ kit: TraceKit) async {
            await kit.setUser(id: "user-123")
            await kit.trackScreen("Cart", contextID: TraceContextID("scene-A"))
            await kit.record(TestPaymentError.timeout, category: "Payment")
            await kit.flush()
        }

        let crashlyticsLike = SpyErrorDestination(identifier: "firebase.crashlytics")
        let beforeKit = await TraceKitBuilder()
            .addErrorDestination(crashlyticsLike)
            .addUserContextDestination(SpyUserContextDestination(identifier: "firebase.crashlytics.user"))
            .addAnalyticsDestination(SpyAnalyticsDestination(identifier: "firebase.analytics"))
            .build()
        await instrument(beforeKit)

        let sentryLike = SpyErrorDestination(identifier: "sentry")
        let afterKit = await TraceKitBuilder()
            .addErrorDestination(sentryLike, policy: DestinationPolicy(sampleRate: 1.0))
            .addUserContextDestination(SpyUserContextDestination(identifier: "sentry.user"))
            .addAnalyticsDestination(SpyAnalyticsDestination(identifier: "firebase.analytics"))
            .build()
        await instrument(afterKit)

        #expect(await crashlyticsLike.recorded.count == 1)
        #expect(await sentryLike.recorded.count == 1)
    }

    // MARK: - 진단 채널

    @Test("진단 payload가 진단 채널로 전달된다")
    func routesDiagnosticsToDiagnosticChannel() async throws {
        let diagnosticSpy = SpyDiagnosticDestination()
        let kit = await TraceKitBuilder().addDiagnosticDestination(diagnosticSpy).build()

        await kit.record(TraceDiagnostic(
            id: "crash-1",
            kind: .crash,
            occurredAt: Date(),
            metadata: ["signal": .string("SIGSEGV")]
        ))
        await kit.flush()

        let diagnostic = try #require(await diagnosticSpy.diagnostics.first)
        #expect(diagnostic.kind == .crash)
        #expect(diagnostic.metadata["signal"] == .string("SIGSEGV"))
    }
}

private actor SuspendedUserContextProvider: UserContextProvider {
    private var requestCount = 0
    private var firstRequestStarted = false
    private var firstRequestStartedWaiter: CheckedContinuation<Void, Never>?
    private var firstRequestWaiter: CheckedContinuation<UserContext, Never>?

    func currentContext() async -> UserContext {
        requestCount += 1
        guard requestCount == 1 else {
            return .minimal(userId: "provider-user")
        }

        firstRequestStarted = true
        firstRequestStartedWaiter?.resume()
        firstRequestStartedWaiter = nil
        return await withCheckedContinuation { continuation in
            firstRequestWaiter = continuation
        }
    }

    func waitUntilFirstRequestStarts() async {
        guard !firstRequestStarted else { return }
        await withCheckedContinuation { continuation in
            firstRequestStartedWaiter = continuation
        }
    }

    func resumeFirstRequest(with context: UserContext) {
        firstRequestWaiter?.resume(returning: context)
        firstRequestWaiter = nil
    }
}
