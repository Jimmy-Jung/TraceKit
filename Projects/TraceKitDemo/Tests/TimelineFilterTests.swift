// TimelineFilterTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
import TraceKit
@testable import TraceKitDemo

@Suite("Timeline filter")
struct TimelineFilterTests {
    @Test("필터가 없으면 모든 signal을 유지한다")
    func returnsEveryRecordWithoutFilters() {
        let records = [makeLog(), makeEvent(), makeScreen()]

        #expect(TimelineFilter().apply(to: records).map(\.id) == records.map(\.id))
    }

    @Test("channel과 kind는 AND 조건으로 필터링한다")
    func filtersByChannelAndKind() {
        let log = makeLog()
        let event = makeEvent()
        let screen = makeScreen()
        let filter = TimelineFilter(channel: .analytics, kind: .event)

        #expect(filter.apply(to: [log, event, screen]).map(\.id) == [event.id])
    }

    @Test("검색은 주요 필드와 metadata를 대소문자 구분 없이 찾는다", arguments: [
        "PAYMENT",
        "checkout-scene",
        "sku-42",
    ])
    func searchesVisibleDetails(_ query: String) {
        let event = makeEvent()

        #expect(TimelineFilter(query: query).matches(event))
    }

    @Test("공백 검색어는 활성 필터로 취급하지 않는다")
    func ignoresWhitespaceOnlyQuery() {
        let filter = TimelineFilter(query: "  \n ")

        #expect(!filter.isActive)
        #expect(filter.matches(makeLog()))
    }

    @Test("새 값을 선택하거나 초기화할 때 기존 값을 변경하지 않는다")
    func returnsNewFilterValues() {
        let original = TimelineFilter(query: "checkout", channel: .analytics, kind: .event)
        let changed = original.selecting(kind: .screen)

        #expect(original.kind == .event)
        #expect(changed.kind == .screen)
        #expect(changed.query == original.query)
        #expect(changed.channel == original.channel)
        #expect(changed.resetting() == TimelineFilter())
    }

    private func makeLog() -> TraceTimelineItem {
        TraceTimelineItem(signal: .log(TraceMessage(
            level: .info,
            message: "장바구니 조회 완료",
            category: "Shopping",
            file: #file,
            function: #function,
            line: #line
        )))
    }

    private func makeEvent() -> TraceTimelineItem {
        TraceTimelineItem(signal: .event(TraceEvent(
            name: "purchase_completed",
            contextID: TraceContextID("checkout-scene"),
            properties: [
                "product_id": .string("SKU-42"),
                "flow": .string("Payment"),
            ]
        )))
    }

    private func makeScreen() -> TraceTimelineItem {
        TraceTimelineItem(signal: .screenView(TraceScreenView(
            contextID: TraceContextID("checkout-scene"),
            name: "Checkout"
        )))
    }
}
