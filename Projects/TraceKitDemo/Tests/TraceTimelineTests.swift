// TraceTimelineTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
import TraceKit
@testable import TraceKitDemo

@Suite("Trace timeline")
@MainActor
struct TraceTimelineTests {
    @Test("최대 보관 수를 넘으면 가장 오래된 signal부터 제거한다")
    func keepsOnlyNewestRecordsAndPreservesLogsCompatibility() {
        let stream = TraceStream(maxRecords: 2)
        let first = makeMessage("first")
        let second = makeMessage("second")
        let third = makeMessage("third")

        stream.append(.log(first))
        stream.append(.log(second))
        stream.append(.log(third))

        #expect(stream.records.count == 2)
        #expect(stream.logs == [second, third])
    }

    @Test("timeline item은 signal 원본과 UI 필터 값을 보존한다")
    func preservesSignalPayloadAndFilterValues() {
        let contextID = TraceContextID("checkout-scene")
        let event = TraceEvent(
            name: "purchase_tapped",
            contextID: contextID,
            properties: ["product_id": .string("SKU-1")]
        )
        let item = TraceTimelineItem(signal: .event(event))

        #expect(item.kind == .event)
        #expect(item.channel == .analytics)
        #expect(item.contextID == contextID.rawValue)
        #expect(item.title == event.name)
        #expect(item.metadata == event.properties)

        guard case let .event(receivedEvent) = item.signal else {
            Issue.record("TraceEvent payload가 보존되지 않음")
            return
        }
        #expect(receivedEvent == event)
    }

    @Test("인메모리 destination은 모든 semantic channel을 같은 stream에 기록한다")
    func destinationReceivesEverySignalKind() async {
        let stream = TraceStream(maxRecords: 20)
        let destination = InMemoryTraceDestination(stream: stream)
        let contextID = TraceContextID("demo-scene")
        let spanID = UUID()

        await destination.log(makeMessage("log", contextID: contextID))
        await destination.record(TraceError(
            error: DemoError.failed,
            contextID: contextID
        ))
        await destination.track(TraceEvent(name: "demo_event", contextID: contextID))
        await destination.track(TraceScreenView(contextID: contextID, name: "FeatureLab"))
        await destination.spanStarted(TraceSpanStarted(
            id: spanID,
            name: "demo_span",
            contextID: contextID
        ))
        await destination.spanEnded(TraceSpanEnded(id: spanID, status: .success))
        await destination.setUserContext(.minimal(userId: "demo-user"))
        await destination.record(TraceDiagnostic(
            id: "diagnostic-1",
            kind: .hang,
            occurredAt: Date()
        ))

        #expect(stream.records.map(\.kind) == [
            .log,
            .error,
            .event,
            .screen,
            .spanStarted,
            .spanEnded,
            .userContext,
            .diagnostic,
        ])
    }

    private func makeMessage(
        _ text: String,
        contextID: TraceContextID? = nil
    ) -> TraceMessage {
        TraceMessage(
            level: .info,
            message: text,
            category: "Test",
            contextID: contextID,
            file: #file,
            function: #function,
            line: #line
        )
    }
}

private enum DemoError: Error {
    case failed
}
