// TraceRouterTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TraceRouter — 채널 라우팅·목적지별 정책·순서 보장")
struct TraceRouterTests {
    // MARK: - 채널 라우팅

    @Test("에러는 에러 채널 목적지에만 도달한다 (C-1)")
    func routesErrorsOnlyToErrorDestinations() async throws {
        let logSpy = SpyLogDestination()
        let errorSpy = SpyErrorDestination()
        let analyticsSpy = SpyAnalyticsDestination()

        let router = TraceRouter(registrations: [
            TraceRouter.Registration(identifier: logSpy.identifier, log: logSpy),
            TraceRouter.Registration(identifier: errorSpy.identifier, error: errorSpy),
            TraceRouter.Registration(identifier: analyticsSpy.identifier, analytics: analyticsSpy),
        ])

        await router.dispatch(.error(TraceError(error: TestPaymentError.timeout)))
        await router.drain()

        #expect(await errorSpy.recorded.count == 1)
        #expect(await logSpy.messages.isEmpty)
        #expect(await analyticsSpy.events.isEmpty)
    }

    @Test("이벤트와 화면은 모두 분석 채널로 간다")
    func routesEventsAndScreensToAnalytics() async {
        let analyticsSpy = SpyAnalyticsDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(identifier: analyticsSpy.identifier, analytics: analyticsSpy),
        ])

        await router.dispatch(.event(TraceEvent(name: "purchase")))
        await router.dispatch(.screenView(TraceScreenView(contextID: nil, name: "Cart")))
        await router.drain()

        #expect(await analyticsSpy.events.map(\.name) == ["purchase"])
        #expect(await analyticsSpy.screens.map(\.name) == ["Cart"])
    }

    // MARK: - 순서 보장 (원칙 9, DoD 7)

    @Test("같은 identifier의 여러 채널이 하나의 lane에서 순서를 유지한다")
    func preservesOrderAcrossChannelsOfSameIdentifier() async {
        // 전달마다 지연을 주어 순서 역전을 유도한다.
        let spy = SpyMultiChannelDestination(delayNanoseconds: 2_000_000)
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                error: spy,
                analytics: spy,
                userContext: spy
            ),
        ])

        await router.dispatch(.userContext(UserContext.minimal(userId: "user-1")))
        await router.dispatch(.screenView(TraceScreenView(contextID: nil, name: "Cart")))
        await router.dispatch(.error(TraceError(error: TestPaymentError.timeout)))
        await router.drain()

        #expect(await spy.received == [
            .userContext("user-1"),
            .screen("Cart"),
            .error(String(reflecting: TestPaymentError.self)),
        ])
    }

    @Test("같은 채널의 연속 전달도 입력 순서를 보존한다")
    func preservesOrderWithinSingleChannel() async {
        let spy = SpyMultiChannelDestination(delayNanoseconds: 500_000)
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(identifier: spy.identifier, log: spy),
        ])

        for index in 0 ..< 20 {
            await router.dispatch(.log(makeTestMessage(message: "m\(index)")))
        }
        await router.drain()

        #expect(await spy.received == (0 ..< 20).map { .log("m\($0)") })
    }

    // MARK: - 목적지별 정책 (M-7, DoD 9)

    @Test("목적지마다 다른 minimumLevel이 적용된다")
    func appliesPerDestinationMinimumLevel() async {
        let verboseSpy = SpyLogDestination(identifier: "verbose")
        let warningSpy = SpyLogDestination(identifier: "warning")

        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: verboseSpy.identifier,
                log: verboseSpy,
                basePolicies: [.log: DestinationPolicy(minimumLevel: .verbose)]
            ),
            TraceRouter.Registration(
                identifier: warningSpy.identifier,
                log: warningSpy,
                basePolicies: [.log: DestinationPolicy(minimumLevel: .warning)]
            ),
        ])

        await router.dispatch(.log(makeTestMessage(level: .debug, message: "debug")))
        await router.dispatch(.log(makeTestMessage(level: .error, message: "error")))
        await router.drain()

        #expect(await verboseSpy.messages.map(\.message) == ["debug", "error"])
        #expect(await warningSpy.messages.map(\.message) == ["error"])
    }

    @Test("sampleRate 0은 전부 차단, 1.0은 전량 통과")
    func appliesPerDestinationSampling() async {
        let blockedSpy = SpyLogDestination(identifier: "blocked")
        let passedSpy = SpyLogDestination(identifier: "passed")

        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: blockedSpy.identifier,
                log: blockedSpy,
                basePolicies: [.log: DestinationPolicy(sampleRate: 0.0)]
            ),
            TraceRouter.Registration(
                identifier: passedSpy.identifier,
                log: passedSpy,
                basePolicies: [.log: DestinationPolicy(sampleRate: 1.0)]
            ),
        ])

        for index in 0 ..< 5 {
            await router.dispatch(.log(makeTestMessage(message: "m\(index)")))
        }
        await router.drain()

        #expect(await blockedSpy.messages.isEmpty)
        #expect(await passedSpy.messages.count == 5)
    }

    @Test("난수를 주입하면 중간 sampleRate가 결정적으로 동작한다")
    func samplingUsesInjectedRandomProvider() async {
        let spy = SpyLogDestination()
        let values: [Double] = [0.05, 0.5, 0.05, 0.9]
        let cursor = CounterBox()

        let router = TraceRouter(
            registrations: [
                TraceRouter.Registration(
                    identifier: spy.identifier,
                    log: spy,
                    basePolicies: [.log: DestinationPolicy(sampleRate: 0.1)]
                ),
            ],
            randomProvider: { values[cursor.next() % values.count] }
        )

        for index in 0 ..< 4 {
            await router.dispatch(.log(makeTestMessage(message: "m\(index)")))
        }
        await router.drain()

        // 0.05 < 0.1 인 1·3번째만 통과한다.
        #expect(await spy.messages.map(\.message) == ["m0", "m2"])
    }

    @Test("rateLimit이 단위 시간당 전달 수를 제한한다")
    func appliesRateLimitPerWindow() async {
        let spy = SpyLogDestination()
        let clock = ClockBox(start: Date(timeIntervalSince1970: 0))

        let router = TraceRouter(
            registrations: [
                TraceRouter.Registration(
                    identifier: spy.identifier,
                    log: spy,
                    basePolicies: [.log: DestinationPolicy(rateLimit: .perMinute(2))]
                ),
            ],
            clock: { clock.now }
        )

        for index in 0 ..< 5 {
            await router.dispatch(.log(makeTestMessage(message: "a\(index)")))
        }
        await router.drain()
        #expect(await spy.messages.count == 2)

        // 다음 윈도우로 넘어가면 다시 허용된다.
        clock.advance(by: 61)
        await router.dispatch(.log(makeTestMessage(message: "b0")))
        await router.drain()
        #expect(await spy.messages.map(\.message) == ["a0", "a1", "b0"])
    }

    // MARK: - 로그 버퍼링 (M-8)

    @Test("bounded 버퍼는 maxCount 도달 시에만 전달한다")
    func boundedBufferFlushesAtThreshold() async {
        let spy = SpyLogDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                buffering: .bounded(maxCount: 3, flushEvery: 0)
            ),
        ])

        await router.dispatch(.log(makeTestMessage(message: "m0")))
        await router.dispatch(.log(makeTestMessage(message: "m1")))
        await router.drain()
        #expect(await spy.messages.isEmpty)

        await router.dispatch(.log(makeTestMessage(message: "m2")))
        await router.drain()
        #expect(await spy.messages.map(\.message) == ["m0", "m1", "m2"])
        #expect(await spy.flushCount == 1)
    }

    @Test("flushAll은 남은 버퍼를 내보내고 flush()를 호출한다")
    func flushAllDrainsRemainingBuffer() async {
        let spy = SpyLogDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                buffering: .bounded(maxCount: 100, flushEvery: 0)
            ),
        ])

        await router.dispatch(.log(makeTestMessage(message: "m0")))
        await router.flushAll()

        #expect(await spy.messages.map(\.message) == ["m0"])
        #expect(await spy.flushCount >= 1)
    }

    @Test("에러·이벤트·스팬은 버퍼링 대상이 아니다 (이중 버퍼링 방지)")
    func nonLogChannelsAreNeverBuffered() async {
        let spy = SpyMultiChannelDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                error: spy,
                analytics: spy,
                buffering: .bounded(maxCount: 1000, flushEvery: 0)
            ),
        ])

        await router.dispatch(.log(makeTestMessage(message: "buffered")))
        await router.dispatch(.error(TraceError(error: TestPaymentError.timeout)))
        await router.dispatch(.event(TraceEvent(name: "immediate")))
        await router.drain()

        let received = await spy.received
        #expect(!received.contains(.log("buffered")))
        #expect(received.contains(.error(String(reflecting: TestPaymentError.self))))
        #expect(received.contains(.event("immediate")))
    }

    @Test("bounded→immediate 전환 시 잔류 버퍼가 순서대로 먼저 전달된다 (리뷰 H4 회귀)")
    func bufferingSwitchFlushesStrandedMessagesInOrder() async {
        let spy = SpyLogDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                buffering: .bounded(maxCount: 100, flushEvery: 0)
            ),
        ])

        await router.dispatch(.log(makeTestMessage(message: "m0")))
        await router.dispatch(.log(makeTestMessage(message: "m1")))

        await router.apply(TraceRuntimeConfiguration(logBuffering: .immediate))
        await router.dispatch(.log(makeTestMessage(message: "m2")))
        await router.drain()

        // 좌초 없음 + FIFO 유지
        #expect(await spy.messages.map(\.message) == ["m0", "m1", "m2"])
    }

    @Test("bounded→immediate 전환 시 stale 타이머가 남지 않는다 (리뷰 H4 회귀)")
    func bufferingSwitchCancelsStaleTimers() async {
        let spy = SpyLogDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                buffering: .bounded(maxCount: 100, flushEvery: 60)
            ),
        ])

        await router.startBufferTimers()
        #expect(await router.activeFlushTimerCount == 1)

        await router.apply(TraceRuntimeConfiguration(logBuffering: .immediate))
        #expect(await router.activeFlushTimerCount == 0)

        // 되돌리면 다시 생성된다
        await router.apply(TraceRuntimeConfiguration(
            logBuffering: .bounded(maxCount: 100, flushEvery: 60)
        ))
        #expect(await router.activeFlushTimerCount == 1)
    }

    @Test("measure 완료 후 pendingSpanCount가 0으로 돌아온다 (리뷰 M3)")
    func pendingSpanCountReturnsToZero() async {
        let performanceSpy = SpyPerformanceDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: performanceSpy.identifier,
                performance: performanceSpy
            ),
        ])

        let started = TraceSpanStarted(name: "checkout")
        await router.dispatch(.spanStarted(started))
        #expect(await router.pendingSpanCount == 1)

        await router.dispatch(.spanEnded(TraceSpanEnded(id: started.id, status: .success)))
        #expect(await router.pendingSpanCount == 0)

        // shutdown은 endSpan 누락으로 남은 대장도 비운다
        await router.dispatch(.spanStarted(TraceSpanStarted(name: "leaked")))
        await router.shutdown()
        #expect(await router.pendingSpanCount == 0)
    }

    // MARK: - 런타임 설정 반영

    @Test("비활성 목적지는 전달 대상에서 빠진다")
    func skipsDisabledDestinations() async {
        let enabledSpy = SpyLogDestination(identifier: "on")
        let disabledSpy = SpyLogDestination(identifier: "off")

        let router = TraceRouter(registrations: [
            TraceRouter.Registration(identifier: enabledSpy.identifier, log: enabledSpy),
            TraceRouter.Registration(identifier: disabledSpy.identifier, log: disabledSpy),
        ])

        await router.apply(TraceRuntimeConfiguration(enabledDestinationIDs: ["on"]))
        await router.dispatch(.log(makeTestMessage()))
        await router.drain()

        #expect(await enabledSpy.messages.count == 1)
        #expect(await disabledSpy.messages.isEmpty)
    }

    @Test("런타임 정책이 빌더 기준 정책을 덮어쓴다")
    func runtimePolicyOverridesBasePolicy() async {
        let spy = SpyLogDestination(identifier: "target")
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: spy.identifier,
                log: spy,
                basePolicies: [.log: DestinationPolicy(minimumLevel: .verbose)]
            ),
        ])

        await router.apply(TraceRuntimeConfiguration(
            destinationPolicies: ["target": DestinationPolicy(minimumLevel: .error)]
        ))

        await router.dispatch(.log(makeTestMessage(level: .info, message: "info")))
        await router.dispatch(.log(makeTestMessage(level: .error, message: "error")))
        await router.drain()

        #expect(await spy.messages.map(\.message) == ["error"])
    }

    @Test("defaultPolicy는 개별 항목이 없는 목적지에만 적용된다")
    func defaultPolicyAppliesToUnlistedDestinations() async {
        let specificSpy = SpyLogDestination(identifier: "specific")
        let fallbackSpy = SpyLogDestination(identifier: "fallback")

        let router = TraceRouter(registrations: [
            TraceRouter.Registration(identifier: specificSpy.identifier, log: specificSpy),
            TraceRouter.Registration(identifier: fallbackSpy.identifier, log: fallbackSpy),
        ])

        await router.apply(TraceRuntimeConfiguration(
            destinationPolicies: ["specific": DestinationPolicy(sampleRate: 1.0)],
            defaultPolicy: DestinationPolicy(sampleRate: 0.0)
        ))

        await router.dispatch(.log(makeTestMessage()))
        await router.drain()

        #expect(await specificSpy.messages.count == 1)
        #expect(await fallbackSpy.messages.isEmpty)
    }
}

// MARK: - 테스트 보조

/// 호출 순서를 세는 상자 — 결정적 샘플링 주입용
private final class CounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let current = value
        value += 1
        return current
    }
}

/// 수동으로 진행시키는 시계 — 레이트리밋 검증용
private final class ClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(start: Date) {
        current = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        current = current.addingTimeInterval(interval)
    }
}
