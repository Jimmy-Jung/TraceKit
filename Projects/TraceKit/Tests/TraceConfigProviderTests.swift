// TraceConfigProviderTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TraceConfigProvider — 현재값 우선 스트림 (R-7, DoD 10)")
struct TraceConfigProviderTests {
    @Test("StaticConfigProvider는 현재값 1건을 방출하고 종료한다")
    func staticProviderEmitsCurrentThenFinishes() async {
        let provider = StaticConfigProvider(TraceRuntimeConfiguration(minimumLevel: .warning))

        var received: [TraceLevel] = []
        for await configuration in await provider.configurations() {
            received.append(configuration.minimumLevel)
        }

        #expect(received == [.warning])
    }

    @Test("구독 즉시 현재 snapshot을 첫 값으로 받는다")
    func firstElementIsCurrentSnapshot() async throws {
        let provider = MutableConfigProvider(TraceRuntimeConfiguration(minimumLevel: .verbose))
        await provider.update(TraceRuntimeConfiguration(minimumLevel: .error))

        var iterator = await provider.configurations().makeAsyncIterator()
        let first = try #require(await iterator.next())

        #expect(first.minimumLevel == .error)
    }

    @Test("snapshot 캡처와 observer 등록 사이 갱신을 놓치지 않는다")
    func doesNotMissUpdatesBetweenSnapshotAndObserver() async throws {
        let provider = MutableConfigProvider(TraceRuntimeConfiguration(minimumLevel: .verbose))

        var iterator = await provider.configurations().makeAsyncIterator()
        _ = try #require(await iterator.next())

        await provider.update(TraceRuntimeConfiguration(minimumLevel: .fatal))
        let next = try #require(await iterator.next())

        #expect(next.minimumLevel == .fatal)
    }

    @Test("구독마다 독립적인 스트림을 만든다")
    func createsIndependentStreamPerSubscription() async throws {
        let provider = MutableConfigProvider()

        var first = await provider.configurations().makeAsyncIterator()
        var second = await provider.configurations().makeAsyncIterator()

        _ = try #require(await first.next())
        _ = try #require(await second.next())
        #expect(await provider.subscriberCount == 2)

        await provider.update(TraceRuntimeConfiguration(minimumLevel: .error))

        #expect(try #require(await first.next()).minimumLevel == .error)
        #expect(try #require(await second.next()).minimumLevel == .error)
    }

    @Test("소비 Task 취소 시 observer가 해제된다")
    func releasesObserverWhenConsumerCancels() async throws {
        let provider = MutableConfigProvider()

        let task = Task {
            for await _ in await provider.configurations() {
                // 첫 값만 받고 계속 대기한다.
            }
        }

        // 구독이 등록될 때까지 잠깐 양보한다.
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(await provider.subscriberCount == 1)

        task.cancel()
        await provider.finish()

        _ = await task.value
        #expect(await provider.subscriberCount == 0)
    }

    @Test("finish()는 모든 스트림을 종료한다")
    func finishTerminatesAllStreams() async {
        let provider = MutableConfigProvider()
        let stream = await provider.configurations()

        await provider.finish()

        var count = 0
        for await _ in stream { count += 1 }

        // 첫 snapshot 1건만 받고 종료된다.
        #expect(count == 1)
    }

    @Test("LaunchArgumentConfigProvider는 인자를 설정으로 방출한다")
    func launchArgumentProviderEmitsParsedConfiguration() async throws {
        let provider = LaunchArgumentConfigProvider(
            arguments: ["app", "-logLevel", "ERROR"]
        )

        var iterator = await provider.configurations().makeAsyncIterator()
        let configuration = try #require(await iterator.next())

        #expect(configuration.minimumLevel == .error)
    }
}
