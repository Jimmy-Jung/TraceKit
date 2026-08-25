// TraceConfigProvider.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 제어 평면 슬롯 — Remote Config 종속을 교체 가능하게 만든다
///
/// Firebase Remote Config는 Firebase 제품입니다. 데이터 평면(destination)만
/// 추상화하면 Sentry+Mixpanel 스택으로 교체할 때 "런타임 동적 설정" 기능이
/// 통째로 소실됩니다. 이 프로토콜이 그 반쪽 캡슐화를 메웁니다.
///
/// ## 구현 계약
/// 1. 구독마다 **새 스트림**을 만든다.
/// 2. 현재 snapshot을 **첫 element로 방출**한 뒤 변경값을 순서대로 방출한다.
/// 3. snapshot 캡처와 observer 등록은 **같은 isolation 구간**에서 끝낸다 —
///    그 사이의 갱신을 놓치는 race를 없앤다(R-7).
/// 4. `continuation.onTermination`에서 observer를 해제한다.
/// 5. configuration은 누적 이벤트가 아니라 상태 snapshot이므로
///    `.bufferingNewest(1)`로 중간 값을 합쳐도 된다. 단 첫 관찰값은 항상 최신 상태여야 한다.
public protocol TraceConfigProvider: Sendable {
    func configurations() async -> AsyncStream<TraceRuntimeConfiguration>
}

// MARK: - StaticConfigProvider

/// 고정 설정을 한 번 방출하고 종료하는 provider
public struct StaticConfigProvider: TraceConfigProvider {
    public let configuration: TraceRuntimeConfiguration

    public init(_ configuration: TraceRuntimeConfiguration) {
        self.configuration = configuration
    }

    public func configurations() async -> AsyncStream<TraceRuntimeConfiguration> {
        let snapshot = configuration
        return AsyncStream { continuation in
            continuation.yield(snapshot)
            continuation.finish()
        }
    }
}

// MARK: - MutableConfigProvider

/// 코드에서 값을 밀어 넣을 수 있는 provider
///
/// 설정 화면·UI 테스트·계약 테스트에서 원격 provider를 대신합니다.
/// 실제 Remote Config 구현체도 이 구조(현재값 우선 방출 + observer 해제)를 따릅니다.
public actor MutableConfigProvider: TraceConfigProvider {
    private var current: TraceRuntimeConfiguration
    private var continuations: [UUID: AsyncStream<TraceRuntimeConfiguration>.Continuation] = [:]

    public init(_ initial: TraceRuntimeConfiguration = .default) {
        current = initial
    }

    /// 현재 설정
    public var configuration: TraceRuntimeConfiguration { current }

    public func configurations() async -> AsyncStream<TraceRuntimeConfiguration> {
        let id = UUID()
        var captured: AsyncStream<TraceRuntimeConfiguration>.Continuation?

        let stream = AsyncStream<TraceRuntimeConfiguration>(
            bufferingPolicy: .bufferingNewest(1)
        ) { continuation in
            captured = continuation
        }

        guard let continuation = captured else { return stream }

        // 현재 snapshot 방출과 observer 등록을 같은 actor 구간에서 끝낸다 (R-7).
        continuation.yield(current)
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(id) }
        }

        return stream
    }

    /// 새 설정을 모든 구독자에게 방출한다.
    public func update(_ configuration: TraceRuntimeConfiguration) {
        current = configuration
        for continuation in continuations.values {
            continuation.yield(configuration)
        }
    }

    /// 모든 스트림을 종료한다.
    public func finish() {
        for continuation in continuations.values {
            continuation.finish()
        }
        continuations.removeAll()
    }

    /// 현재 구독자 수 — 해제 검증용
    public var subscriberCount: Int { continuations.count }

    private func removeContinuation(_ id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
