// TraceRouter.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 채널별 프로토콜 conformance에 따라 시그널을 목적지로 보내는 라우터
///
/// - 목적지별 정책(레벨·샘플링·레이트리밋)을 적용합니다.
/// - identifier 단위 ordered lane으로 전달 순서를 보존합니다.
/// - 로그 채널만 목적지별 bounded buffer를 지원합니다. 에러·이벤트·스팬은
///   정제 후 즉시 전달하고 벤더 SDK의 자체 batching에 맡깁니다(M-8).
///
/// ## 순서 보장 방식
/// lane의 key는 채널이 아니라 **destination identifier**입니다.
/// 같은 어댑터가 log·error·performance·user-context로 각각 등록되어도
/// 하나의 lane에서 순서가 이어져야 `setUserContext` → screen breadcrumb →
/// `record(error:)`의 인과관계가 유지됩니다(원칙 9).
///
/// lane은 "직전 작업의 완료를 기다린 뒤 실행되는 Task 체인"입니다.
/// 체인 연결이 router actor 안에서 동기적으로 일어나므로 등록 순서가 그대로 실행 순서가 됩니다.
/// 기본 Router는 `TaskGroup`을 만들지 않습니다 — 병렬화는 실제 프로파일링으로
/// 병목이 확인된 뒤 opt-in으로 추가합니다.
public actor TraceRouter {
    // MARK: - Registration

    /// 목적지 1개의 채널별 등록 정보
    struct Registration {
        let identifier: String

        var log: (any TraceLogDestination)?
        var error: (any TraceErrorDestination)?
        var analytics: (any TraceAnalyticsDestination)?
        var performance: (any TracePerformanceDestination)?
        var userContext: (any TraceUserContextDestination)?
        var diagnostic: (any TraceDiagnosticDestination)?

        /// 빌더에서 고정한 기준 정책. 런타임 설정은 이 위에 덮어씁니다.
        var basePolicies: [TraceChannel: DestinationPolicy] = [:]

        /// 로그 채널 버퍼링 정책
        var buffering: TraceLogBufferingPolicy = .immediate

        /// 이 목적지가 채택한 채널 목록
        var channels: Set<TraceChannel> {
            var result: Set<TraceChannel> = []
            if log != nil { result.insert(.log) }
            if error != nil { result.insert(.error) }
            if analytics != nil { result.insert(.analytics) }
            if performance != nil { result.insert(.performance) }
            if userContext != nil { result.insert(.userContext) }
            if diagnostic != nil { result.insert(.diagnostic) }
            return result
        }
    }

    private struct RateWindowKey: Hashable {
        let identifier: String
        let channel: TraceChannel
    }

    private struct RateWindow {
        var startedAt: Date
        var count: Int
    }

    // MARK: - State

    /// 등록 순서를 유지한다 — 목적지 간 전달 순서가 결정적이어야 테스트가 가능하다.
    private let registrations: [Registration]

    /// identifier별 lane의 꼬리 작업
    private var laneTails: [String: Task<Void, Never>] = [:]

    /// lane에 등록된 누적 작업 수 — `drain()`이 진행 여부를 판정하는 데 사용
    private var enqueuedCount = 0

    /// 런타임 설정이 덮어쓴 목적지별 정책 (identifier 단위, 전 채널 적용)
    private var runtimePolicies: [String: DestinationPolicy] = [:]

    /// 개별 항목이 없는 목적지에 적용할 런타임 기본 정책
    private var runtimeDefaultPolicy: DestinationPolicy?

    /// 런타임이 덮어쓴 로그 버퍼링 정책
    private var runtimeBuffering: TraceLogBufferingPolicy?

    /// 활성 목적지 목록. nil이면 전부 활성
    private var enabledIdentifiers: Set<String>?

    private var rateWindows: [RateWindowKey: RateWindow] = [:]

    /// `spanStarted`를 실제로 받은 목적지 — 종료는 반드시 같은 목적지에만 전달한다.
    private var spanRecipients: [UUID: [String]] = [:]

    /// 로그 채널 목적지별 버퍼
    private var logBuffers: [String: [TraceMessage]] = [:]

    /// 로그 버퍼 자동 플러시 타이머
    private var flushTimers: [String: Task<Void, Never>] = [:]

    /// 샘플링 난수 — 테스트에서 결정적 동작을 만들기 위해 주입 가능
    private let randomProvider: @Sendable () -> Double

    /// 현재 시각 — 레이트리밋 테스트에서 시간 진행을 주입 가능
    private let clock: @Sendable () -> Date

    init(
        registrations: [Registration],
        randomProvider: @escaping @Sendable () -> Double = { Double.random(in: 0.0 ..< 1.0) },
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.registrations = registrations
        self.randomProvider = randomProvider
        self.clock = clock
    }

    deinit {
        for timer in flushTimers.values {
            timer.cancel()
        }
    }

    /// 등록된 목적지 identifier 목록
    public var registeredIdentifiers: Set<String> {
        Set(registrations.map(\.identifier))
    }

    // MARK: - Lifecycle

    /// 버퍼 자동 플러시 타이머를 (재)구성한다.
    ///
    /// 기존 타이머를 전부 해제한 뒤 현재 유효 정책이 bounded인 목적지에만 새로 만든다.
    /// bounded가 아니게 된 목적지의 stale 타이머가 잔존하지 않게 하기 위함이다.
    func startBufferTimers() {
        for timer in flushTimers.values {
            timer.cancel()
        }
        flushTimers.removeAll()

        for registration in registrations {
            guard registration.log != nil else { continue }
            guard case let .bounded(_, flushEvery) = buffering(for: registration), flushEvery > 0 else {
                continue
            }

            let identifier = registration.identifier
            flushTimers[identifier] = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: UInt64(flushEvery * 1_000_000_000))
                    guard !Task.isCancelled else { break }
                    await self?.flushLogBuffer(identifier: identifier)
                }
            }
        }
    }

    /// 타이머를 정지하고 남은 버퍼를 모두 내보낸다.
    func shutdown() async {
        for timer in flushTimers.values {
            timer.cancel()
        }
        flushTimers.removeAll()
        spanRecipients.removeAll()
        await flushAll()
    }

    /// 활성 플러시 타이머 수 — stale 타이머 검증용
    var activeFlushTimerCount: Int { flushTimers.count }

    // MARK: - 런타임 설정

    /// 검증을 마친 런타임 설정을 반영한다.
    ///
    /// - Returns: 직전 설정에서는 꺼져 있었고 이번 설정에서 다시 켜진 identifier
    @discardableResult
    func apply(_ configuration: TraceRuntimeConfiguration) -> Set<String> {
        applyConfiguration(configuration)
    }

    /// 설정 반영과 재활성화된 user-context 목적지의 상태 복구를 한 actor turn에서 처리한다.
    @discardableResult
    func apply(
        _ configuration: TraceRuntimeConfiguration,
        synchronizingUserContext context: UserContext?
    ) -> Set<String> {
        let reenabledIdentifiers = applyConfiguration(configuration)
        synchronizeUserContext(context, to: reenabledIdentifiers)
        return reenabledIdentifiers
    }

    private func applyConfiguration(_ configuration: TraceRuntimeConfiguration) -> Set<String> {
        let previouslyEnabled = enabledIdentifiers ?? registeredIdentifiers
        let newlyEnabled = configuration.enabledDestinationIDs ?? registeredIdentifiers

        runtimePolicies = configuration.destinationPolicies
        runtimeDefaultPolicy = configuration.defaultPolicy
        enabledIdentifiers = configuration.enabledDestinationIDs

        guard runtimeBuffering != configuration.logBuffering else {
            return newlyEnabled.subtracting(previouslyEnabled)
        }

        // 정책 전환 전에 기존 버퍼를 순서대로 내보낸다.
        // 전환 후 새 메시지가 먼저 나가 FIFO가 역전되거나, 잔류 메시지가
        // flushAll 전까지 좌초되는 것을 막는다 (원칙 9).
        for registration in registrations where registration.log != nil {
            flushLogBuffer(identifier: registration.identifier)
        }

        runtimeBuffering = configuration.logBuffering
        startBufferTimers()
        return newlyEnabled.subtracting(previouslyEnabled)
    }

    /// 재활성화된 목적지가 다음 이벤트를 받기 전에 현재 사용자 상태를 복구한다.
    ///
    /// 일반 dispatch의 sampling/rate limit을 거치면 identity 동기화가 다시 누락될 수
    /// 있으므로, 명시적으로 재활성화된 user-context registration에만 직접 enqueue한다.
    private func synchronizeUserContext(
        _ context: UserContext?,
        to identifiers: Set<String>
    ) {
        guard !identifiers.isEmpty else { return }

        for registration in registrations where identifiers.contains(registration.identifier) {
            guard registration.userContext != nil else { continue }
            guard isEnabled(registration.identifier) else { continue }
            deliver(.userContext(context), to: registration)
        }
    }

    // MARK: - Dispatch

    /// 시그널을 채널에 맞는 목적지로 보낸다.
    public func dispatch(_ signal: TraceSignal) {
        switch signal {
        case let .spanStarted(span):
            dispatchSpanStarted(span)
        case let .spanEnded(span):
            dispatchSpanEnded(span)
        default:
            dispatchRouted(signal)
        }
    }

    /// 모든 로그 버퍼를 내보내고 각 목적지의 `flush()`를 호출한다.
    public func flushAll() async {
        for registration in registrations {
            guard let destination = registration.log else { continue }
            flushLogBuffer(identifier: registration.identifier)
            enqueue(identifier: registration.identifier) {
                await destination.flush()
            }
        }
        await drain()
    }

    /// 등록된 모든 lane의 대기 작업이 끝날 때까지 기다린다.
    public func drain() async {
        var lastObservedCount = -1
        while enqueuedCount != lastObservedCount {
            lastObservedCount = enqueuedCount
            for task in laneTails.values {
                await task.value
            }
        }
    }

    // MARK: - Private: 채널 라우팅

    private func dispatchRouted(_ signal: TraceSignal) {
        let channel = signal.channel

        for registration in registrations {
            guard registration.channels.contains(channel) else { continue }
            guard isEnabled(registration.identifier) else { continue }

            let policy = effectivePolicy(for: registration, channel: channel)
            guard passesLevel(signal, policy: policy) else { continue }
            guard passesSampling(policy) else { continue }
            guard passesRateLimit(
                identifier: registration.identifier,
                channel: channel,
                policy: policy
            ) else { continue }

            deliver(signal, to: registration)
        }
    }

    private func deliver(_ signal: TraceSignal, to registration: Registration) {
        let identifier = registration.identifier

        switch signal {
        case let .log(message):
            guard let destination = registration.log else { return }
            switch buffering(for: registration) {
            case .immediate:
                enqueue(identifier: identifier) { await destination.log(message) }
            case let .bounded(maxCount, _):
                logBuffers[identifier, default: []].append(message)
                if logBuffers[identifier, default: []].count >= maxCount {
                    flushLogBuffer(identifier: identifier)
                }
            }

        case let .error(error):
            guard let destination = registration.error else { return }
            enqueue(identifier: identifier) { await destination.record(error) }

        case let .event(event):
            guard let destination = registration.analytics else { return }
            enqueue(identifier: identifier) { await destination.track(event) }

        case let .screenView(screen):
            guard let destination = registration.analytics else { return }
            enqueue(identifier: identifier) { await destination.track(screen) }

        case let .userContext(context):
            guard let destination = registration.userContext else { return }
            enqueue(identifier: identifier) { await destination.setUserContext(context) }

        case let .diagnostic(diagnostic):
            guard let destination = registration.diagnostic else { return }
            enqueue(identifier: identifier) { await destination.record(diagnostic) }

        case let .spanStarted(span):
            guard let destination = registration.performance else { return }
            enqueue(identifier: identifier) { await destination.spanStarted(span) }

        case let .spanEnded(span):
            guard let destination = registration.performance else { return }
            enqueue(identifier: identifier) { await destination.spanEnded(span) }
        }
    }

    // MARK: - Private: 스팬 lifecycle

    /// 샘플링은 시작에서 한 번만 결정하고 수신 목적지를 기록해 둔다.
    private func dispatchSpanStarted(_ span: TraceSpanStarted) {
        var recipients: [String] = []

        for registration in registrations {
            guard registration.performance != nil else { continue }
            guard isEnabled(registration.identifier) else { continue }

            let policy = effectivePolicy(for: registration, channel: .performance)
            guard passesSampling(policy) else { continue }
            guard passesRateLimit(
                identifier: registration.identifier,
                channel: .performance,
                policy: policy
            ) else { continue }

            recipients.append(registration.identifier)
            deliver(.spanStarted(span), to: registration)
        }

        guard !recipients.isEmpty else { return }
        spanRecipients[span.id] = recipients
    }

    /// 시작을 전달한 목적지에만 종료를 전달한다.
    ///
    /// 스팬 도중 런타임 설정이 목적지를 비활성화해도, 이미 열린 native handle을
    /// 정리할 수 있도록 종료는 반드시 도달시킵니다.
    private func dispatchSpanEnded(_ span: TraceSpanEnded) {
        guard let recipients = spanRecipients.removeValue(forKey: span.id) else { return }

        for identifier in recipients {
            guard let registration = registrations.first(where: { $0.identifier == identifier }) else {
                continue
            }
            deliver(.spanEnded(span), to: registration)
        }
    }

    /// 종료되지 않은 스팬 수 — 누수 검증용
    ///
    /// `measure`는 종료를 보장하지만 수동 `startSpan`은 호출부 책임이다.
    /// 이 값이 계속 증가하면 endSpan 누락을 의심할 것. `shutdown()`이 대장을 비운다.
    public var pendingSpanCount: Int { spanRecipients.count }

    // MARK: - Private: 정책 판정

    private func isEnabled(_ identifier: String) -> Bool {
        guard let enabledIdentifiers else { return true }
        return enabledIdentifiers.contains(identifier)
    }

    private func effectivePolicy(
        for registration: Registration,
        channel: TraceChannel
    ) -> DestinationPolicy {
        runtimePolicies[registration.identifier]
            ?? runtimeDefaultPolicy
            ?? registration.basePolicies[channel]
            ?? .unrestricted
    }

    private func buffering(for registration: Registration) -> TraceLogBufferingPolicy {
        runtimeBuffering ?? registration.buffering
    }

    private func passesLevel(_ signal: TraceSignal, policy: DestinationPolicy) -> Bool {
        guard let minimumLevel = policy.minimumLevel else { return true }
        guard let level = signal.level else { return true }
        return level >= minimumLevel
    }

    private func passesSampling(_ policy: DestinationPolicy) -> Bool {
        if policy.sampleRate >= 1.0 { return true }
        if policy.sampleRate <= 0.0 { return false }
        return randomProvider() < policy.sampleRate
    }

    private func passesRateLimit(
        identifier: String,
        channel: TraceChannel,
        policy: DestinationPolicy
    ) -> Bool {
        guard let rateLimit = policy.rateLimit, rateLimit.isValid else { return true }

        let key = RateWindowKey(identifier: identifier, channel: channel)
        let now = clock()

        guard var window = rateWindows[key] else {
            rateWindows[key] = RateWindow(startedAt: now, count: 1)
            return true
        }

        if now.timeIntervalSince(window.startedAt) >= rateLimit.interval {
            rateWindows[key] = RateWindow(startedAt: now, count: 1)
            return true
        }

        guard window.count < rateLimit.maxCount else { return false }

        window.count += 1
        rateWindows[key] = window
        return true
    }

    // MARK: - Private: 로그 버퍼

    private func flushLogBuffer(identifier: String) {
        guard let registration = registrations.first(where: { $0.identifier == identifier }),
              let destination = registration.log,
              let messages = logBuffers[identifier],
              !messages.isEmpty
        else { return }

        logBuffers[identifier] = []

        enqueue(identifier: identifier) {
            for message in messages {
                await destination.log(message)
            }
            await destination.flush()
        }
    }

    // MARK: - Private: Lane

    /// 작업을 identifier의 lane 꼬리에 이어 붙인다.
    ///
    /// router actor 안에서 동기적으로 실행되므로 호출 순서 = 체인 순서 = 실행 순서다.
    private func enqueue(identifier: String, _ work: @escaping @Sendable () async -> Void) {
        let previous = laneTails[identifier]
        enqueuedCount += 1
        laneTails[identifier] = Task {
            await previous?.value
            await work()
        }
    }
}
