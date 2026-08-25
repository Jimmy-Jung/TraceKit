// TraceTestSupport.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
@testable import TraceKit

// MARK: - 채널별 스파이

/// 로그 채널만 지원하는 스파이
actor SpyLogDestination: TraceLogDestination {
    nonisolated let identifier: String
    private(set) var messages: [TraceMessage] = []
    private(set) var flushCount = 0

    init(identifier: String = "spy.log") {
        self.identifier = identifier
    }

    func log(_ message: TraceMessage) async {
        messages.append(message)
    }

    func flush() async {
        flushCount += 1
    }
}

/// 에러 채널만 지원하는 스파이 — 채널 프로토콜이 좁아 스파이가 한 화면에 들어온다(ISP)
actor SpyErrorDestination: TraceErrorDestination {
    nonisolated let identifier: String
    private(set) var recorded: [TraceError] = []

    init(identifier: String = "spy.error") {
        self.identifier = identifier
    }

    func record(_ error: TraceError) async {
        recorded.append(error)
    }
}

/// 분석 채널만 지원하는 스파이
actor SpyAnalyticsDestination: TraceAnalyticsDestination {
    nonisolated let identifier: String
    private(set) var events: [TraceEvent] = []
    private(set) var screens: [TraceScreenView] = []

    init(identifier: String = "spy.analytics") {
        self.identifier = identifier
    }

    func track(_ event: TraceEvent) async {
        events.append(event)
    }

    func track(_ screen: TraceScreenView) async {
        screens.append(screen)
    }
}

/// 성능 채널 스파이 — 벤더 native handle 수명주기를 흉내낸다
actor SpyPerformanceDestination: TracePerformanceDestination {
    nonisolated let identifier: String

    /// 열려 있는 native handle
    private(set) var openHandles: [UUID: TraceSpanStarted] = [:]
    private(set) var startedSpans: [TraceSpanStarted] = []
    private(set) var endedSpans: [TraceSpanEnded] = []

    /// spanStarted 없이 도착한 종료 수
    private(set) var orphanEndCount = 0

    init(identifier: String = "spy.performance") {
        self.identifier = identifier
    }

    func spanStarted(_ span: TraceSpanStarted) async {
        openHandles[span.id] = span
        startedSpans.append(span)
    }

    func spanEnded(_ span: TraceSpanEnded) async {
        guard openHandles.removeValue(forKey: span.id) != nil else {
            orphanEndCount += 1
            return
        }
        endedSpans.append(span)
    }
}

/// 사용자 컨텍스트 채널 스파이
actor SpyUserContextDestination: TraceUserContextDestination {
    nonisolated let identifier: String
    private(set) var contexts: [UserContext?] = []

    init(identifier: String = "spy.usercontext") {
        self.identifier = identifier
    }

    func setUserContext(_ context: UserContext?) async {
        contexts.append(context)
    }
}

/// 진단 채널 스파이
actor SpyDiagnosticDestination: TraceDiagnosticDestination {
    nonisolated let identifier: String
    private(set) var diagnostics: [TraceDiagnostic] = []

    init(identifier: String = "spy.diagnostic") {
        self.identifier = identifier
    }

    func record(_ diagnostic: TraceDiagnostic) async {
        diagnostics.append(diagnostic)
    }
}

// MARK: - 전 채널 스파이

/// 한 identifier로 모든 채널을 받는 스파이
///
/// 채널이 달라도 **하나의 ordered lane**을 공유하는지 검증합니다.
actor SpyMultiChannelDestination:
    TraceLogDestination,
    TraceErrorDestination,
    TraceAnalyticsDestination,
    TracePerformanceDestination,
    TraceUserContextDestination,
    TraceDiagnosticDestination
{
    /// 도착 순서를 그대로 기록하기 위한 관찰 항목
    enum Received: Sendable, Equatable {
        case log(String)
        case error(String)
        case event(String)
        case screen(String)
        case spanStarted(UUID)
        case spanEnded(UUID)
        case userContext(String?)
        case diagnostic(String)
        case flush
    }

    nonisolated let identifier: String

    /// 각 전달을 지연시켜 순서 역전을 유도한다.
    private let delayNanoseconds: UInt64

    private(set) var received: [Received] = []

    init(identifier: String = "spy.multi", delayNanoseconds: UInt64 = 0) {
        self.identifier = identifier
        self.delayNanoseconds = delayNanoseconds
    }

    private func append(_ item: Received) async {
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        received.append(item)
    }

    func log(_ message: TraceMessage) async { await append(.log(message.message)) }
    func flush() async { await append(.flush) }
    func record(_ error: TraceError) async { await append(.error(error.errorTypeName)) }
    func track(_ event: TraceEvent) async { await append(.event(event.name)) }
    func track(_ screen: TraceScreenView) async { await append(.screen(screen.name)) }
    func spanStarted(_ span: TraceSpanStarted) async { await append(.spanStarted(span.id)) }
    func spanEnded(_ span: TraceSpanEnded) async { await append(.spanEnded(span.id)) }
    func setUserContext(_ context: UserContext?) async { await append(.userContext(context?.userId)) }
    func record(_ diagnostic: TraceDiagnostic) async { await append(.diagnostic(diagnostic.id)) }
}

// MARK: - 테스트용 에러

enum TestPaymentError: Error, Equatable {
    case declined(code: Int)
    case timeout
}

enum TestStorageError: Error, Equatable {
    case corrupted
}

// MARK: - 헬퍼

func makeTestMessage(
    level: TraceLevel = .info,
    message: String = "test",
    category: String = "Test",
    contextID: TraceContextID? = nil,
    metadata: [String: TraceMetadataValue]? = nil,
    file: String = #file,
    function: String = #function,
    line: Int = #line
) -> TraceMessage {
    TraceMessage(
        level: level,
        message: message,
        category: category,
        contextID: contextID,
        metadata: metadata,
        file: file,
        function: function,
        line: line
    )
}

// MARK: - 평가 횟수 관찰

/// `@autoclosure` 평가 횟수를 세는 상자 — 조기 필터(H-4) 검증용
final class EvaluationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var evaluationCount = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return evaluationCount
    }

    func evaluate() -> String {
        lock.lock()
        defer { lock.unlock() }
        evaluationCount += 1
        return "평가됨 \(evaluationCount)"
    }
}
