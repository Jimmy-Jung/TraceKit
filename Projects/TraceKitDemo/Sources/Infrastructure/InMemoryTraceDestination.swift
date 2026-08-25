// InMemoryTraceDestination.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

/// 데모 앱 로그 뷰어용 인메모리 목적지
///
/// 모든 semantic channel을 같은 timeline에서 확인한다.
actor InMemoryTraceDestination:
    TraceLogDestination,
    TraceErrorDestination,
    TraceAnalyticsDestination,
    TracePerformanceDestination,
    TraceUserContextDestination,
    TraceDiagnosticDestination
{
    nonisolated let identifier = "in-memory"

    private let stream: TraceStream

    init(stream: TraceStream) {
        self.stream = stream
    }

    func log(_ message: TraceMessage) async {
        await stream.append(.log(message))
    }

    func record(_ error: TraceError) async {
        await stream.append(.error(error))
    }

    func track(_ event: TraceEvent) async {
        await stream.append(.event(event))
    }

    func track(_ screenView: TraceScreenView) async {
        await stream.append(.screenView(screenView))
    }

    func spanStarted(_ span: TraceSpanStarted) async {
        await stream.append(.spanStarted(span))
    }

    func spanEnded(_ span: TraceSpanEnded) async {
        await stream.append(.spanEnded(span))
    }

    func setUserContext(_ context: UserContext?) async {
        await stream.append(.userContext(context))
    }

    func record(_ diagnostic: TraceDiagnostic) async {
        await stream.append(.diagnostic(diagnostic))
    }

    /// 메모리 저장이라 별도 flush가 없다.
    func flush() async {}
}
