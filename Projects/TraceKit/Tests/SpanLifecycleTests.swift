// SpanLifecycleTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("성능 스팬 lifecycle — 문자열 역파싱 제거 (C-3, R-1, DoD 5)")
struct SpanLifecycleTests {
    @Test("measure 성공 경로는 start/end 한 쌍을 전달한다")
    func successPathDeliversStartAndEnd() async throws {
        let performanceSpy = SpyPerformanceDestination()
        let kit = await TraceKitBuilder()
            .addPerformanceDestination(performanceSpy)
            .build()

        let result = await kit.measure(name: "checkout", category: "Payment") { 42 }
        await kit.flush()

        #expect(result == 42)
        #expect(await performanceSpy.startedSpans.map(\.name) == ["checkout"])
        #expect(await performanceSpy.endedSpans.map(\.status) == [.success])
        #expect(await performanceSpy.openHandles.isEmpty)
        #expect(await performanceSpy.orphanEndCount == 0)
    }

    @Test("throw 경로는 failure 상태로 닫고 에러를 다시 던진다")
    func throwPathClosesWithFailure() async throws {
        let performanceSpy = SpyPerformanceDestination()
        let kit = await TraceKitBuilder()
            .addPerformanceDestination(performanceSpy)
            .build()

        await #expect(throws: TestPaymentError.self) {
            try await kit.measure(name: "image_upload") {
                throw TestPaymentError.timeout
            }
        }
        await kit.flush()

        #expect(await performanceSpy.endedSpans.map(\.status) == [.failure])
        #expect(await performanceSpy.openHandles.isEmpty)
    }

    @Test("취소 경로는 cancelled 상태로 닫는다")
    func cancellationPathClosesWithCancelled() async throws {
        let performanceSpy = SpyPerformanceDestination()
        let kit = await TraceKitBuilder()
            .addPerformanceDestination(performanceSpy)
            .build()

        await #expect(throws: CancellationError.self) {
            try await kit.measure(name: "prefetch") {
                throw CancellationError()
            }
        }
        await kit.flush()

        #expect(await performanceSpy.endedSpans.map(\.status) == [.cancelled])
        #expect(await performanceSpy.openHandles.isEmpty)
    }

    @Test("duration은 monotonic 실측값과 일치한다")
    func durationMatchesMonotonicClock() async throws {
        let performanceSpy = SpyPerformanceDestination()
        let kit = await TraceKitBuilder()
            .addPerformanceDestination(performanceSpy)
            .build()

        await kit.measure(name: "sleep") {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        await kit.flush()

        let started = try #require(await performanceSpy.startedSpans.first)
        let ended = try #require(await performanceSpy.endedSpans.first)
        let elapsedNanoseconds = ended.monotonicEndNanoseconds - started.monotonicStartNanoseconds

        // 0ms로 측정되던 As-Is 문제(C-3)가 사라졌는지 확인한다.
        #expect(elapsedNanoseconds >= 15_000_000)
    }

    @Test("샘플링에서 탈락하면 start도 end도 전달되지 않는다")
    func sampledOutSpanDeliversNothing() async {
        let performanceSpy = SpyPerformanceDestination()
        let kit = await TraceKitBuilder()
            .addPerformanceDestination(performanceSpy, policy: DestinationPolicy(sampleRate: 0.0))
            .build()

        await kit.measure(name: "checkout") {}
        await kit.flush()

        #expect(await performanceSpy.startedSpans.isEmpty)
        #expect(await performanceSpy.endedSpans.isEmpty)
        #expect(await performanceSpy.orphanEndCount == 0)
    }

    @Test("start를 받은 목적지에만 end가 간다")
    func endGoesOnlyToDestinationsThatReceivedStart() async {
        let receivingSpy = SpyPerformanceDestination(identifier: "receiving")
        let blockedSpy = SpyPerformanceDestination(identifier: "blocked")

        let kit = await TraceKitBuilder()
            .addPerformanceDestination(receivingSpy)
            .addPerformanceDestination(blockedSpy, policy: DestinationPolicy(sampleRate: 0.0))
            .build()

        await kit.measure(name: "checkout") {}
        await kit.flush()

        #expect(await receivingSpy.endedSpans.count == 1)
        #expect(await blockedSpy.endedSpans.isEmpty)
        #expect(await blockedSpy.orphanEndCount == 0)
    }

    @Test("스팬 도중 목적지를 비활성화해도 end는 도달한다")
    func endReachesDestinationDisabledMidSpan() async throws {
        let performanceSpy = SpyPerformanceDestination(identifier: "perf")
        let kit = await TraceKitBuilder()
            .addPerformanceDestination(performanceSpy)
            .build()

        let started = await kit.startSpan(name: "long_running")

        // 열려 있는 native handle을 정리해야 하므로 비활성화보다 cleanup이 우선한다.
        await kit.configure(TraceRuntimeConfiguration(enabledDestinationIDs: []))
        await kit.endSpan(started, status: .success)
        await kit.flush()

        #expect(await performanceSpy.endedSpans.count == 1)
        #expect(await performanceSpy.openHandles.isEmpty)
    }

    @Test("start 없는 end는 무시된다")
    func unknownSpanEndIsIgnored() async {
        let performanceSpy = SpyPerformanceDestination()
        let router = TraceRouter(registrations: [
            TraceRouter.Registration(
                identifier: performanceSpy.identifier,
                performance: performanceSpy
            ),
        ])

        await router.dispatch(.spanEnded(TraceSpanEnded(id: UUID(), status: .success)))
        await router.drain()

        #expect(await performanceSpy.endedSpans.isEmpty)
        #expect(await performanceSpy.orphanEndCount == 0)
    }

    @Test("스팬 종료 시 로컬 가시성용 breadcrumb 로그가 구조화 메타데이터를 갖는다")
    func spanEmitsStructuredBreadcrumbLog() async throws {
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .build()

        await kit.measure(name: "checkout", category: "Payment") {}
        await kit.flush()

        let message = try #require(await logSpy.messages.first { $0.category == "Payment" })
        #expect(message.message.contains("checkout"))
        #expect(message.metadata?["span_name"] == .string("checkout"))
        #expect(message.metadata?["status"] == .string("success"))
        #expect(message.metadata?["duration_ms"] != nil)
    }
}
