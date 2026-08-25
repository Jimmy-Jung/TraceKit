// TraceStream.swift
// TraceKitDemo
//
// Created by jimmy on 2025-12-15.

import Combine
import Foundation
import TraceKit

@MainActor
final class TraceStream: ObservableObject {
    static let shared = TraceStream()

    @Published private(set) var records: [TraceTimelineItem] = []

    private let maxRecords: Int

    init(maxRecords: Int = 500) {
        self.maxRecords = max(1, maxRecords)
    }

    var logs: [TraceMessage] {
        records.compactMap { item in
            guard case let .log(message) = item.signal else { return nil }
            return message
        }
    }

    func append(_ signal: TraceSignal) {
        records.append(TraceTimelineItem(signal: signal))
        trimOverflow()
    }

    func append(_ message: TraceMessage) {
        append(.log(message))
    }

    func append(contentsOf messages: [TraceMessage]) {
        append(contentsOf: messages.map(TraceSignal.log))
    }

    func append(contentsOf signals: [TraceSignal]) {
        guard !signals.isEmpty else { return }

        records.append(contentsOf: signals.map { TraceTimelineItem(signal: $0) })
        trimOverflow()
    }

    func clear() {
        records.removeAll()
    }

    private func trimOverflow() {
        let overflowCount = records.count - maxRecords
        if overflowCount > 0 {
            records.removeFirst(overflowCount)
        }
    }
}
