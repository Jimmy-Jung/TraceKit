// TraceTimelineItem.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

struct TraceTimelineItem: Identifiable, Sendable {
    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case log
        case error
        case event
        case screen
        case spanStarted
        case spanEnded
        case userContext
        case diagnostic

        var id: Self { self }
    }

    let id: UUID
    let receivedAt: Date
    let signal: TraceSignal

    init(
        id: UUID = UUID(),
        receivedAt: Date = Date(),
        signal: TraceSignal
    ) {
        self.id = id
        self.receivedAt = receivedAt
        self.signal = signal
    }

    var channel: TraceChannel { signal.channel }

    var kind: Kind {
        switch signal {
        case .log: .log
        case .error: .error
        case .event: .event
        case .screenView: .screen
        case .spanStarted: .spanStarted
        case .spanEnded: .spanEnded
        case .userContext: .userContext
        case .diagnostic: .diagnostic
        }
    }

    var level: TraceLevel? { signal.level }

    var title: String {
        switch signal {
        case let .log(message): message.message
        case let .error(error): error.errorTypeName
        case let .event(event): event.name
        case let .screenView(screen): screen.name
        case let .spanStarted(span): span.name
        case let .spanEnded(span): "Span \(span.id.uuidString.prefix(8))"
        case let .userContext(context): context?.userId ?? "사용자 컨텍스트 초기화"
        case let .diagnostic(diagnostic): diagnostic.kind.rawValue
        }
    }

    var detail: String? {
        switch signal {
        case let .log(message): "\(message.fileName):\(message.line)"
        case let .error(error): String(describing: error.error)
        case let .event(event): event.properties.isEmpty ? nil : "속성 \(event.properties.count)개"
        case let .screenView(screen): screen.previousScreen.map { "\($0) → \(screen.name)" }
        case .spanStarted: "시작"
        case let .spanEnded(span): span.status.rawValue
        case let .userContext(context): context?.sessionId
        case let .diagnostic(diagnostic): diagnostic.id
        }
    }

    var category: String {
        switch signal {
        case let .log(message): message.category
        case let .error(error): error.category
        case .event: "Analytics"
        case .screenView: "Screen"
        case let .spanStarted(span): span.category
        case .spanEnded: "Performance"
        case .userContext: "User"
        case .diagnostic: "Diagnostic"
        }
    }

    var contextID: String? {
        switch signal {
        case let .log(message): message.contextID?.rawValue
        case let .error(error): error.contextID?.rawValue
        case let .event(event): event.contextID?.rawValue
        case let .screenView(screen): screen.contextID?.rawValue
        case let .spanStarted(span): span.contextID?.rawValue
        case .spanEnded, .userContext, .diagnostic: nil
        }
    }

    var timestamp: Date {
        switch signal {
        case let .log(message): message.timestamp
        case let .error(error): error.timestamp
        case let .event(event): event.timestamp
        case let .screenView(screen): screen.timestamp
        case let .spanStarted(span): span.startedAt
        case let .diagnostic(diagnostic): diagnostic.occurredAt
        case .spanEnded, .userContext: receivedAt
        }
    }

    var metadata: [String: TraceMetadataValue] {
        switch signal {
        case let .log(message): message.metadata ?? [:]
        case let .error(error): error.metadata
        case let .event(event): event.properties
        case let .screenView(screen): screen.properties
        case let .spanStarted(span): span.metadata
        case let .spanEnded(span): span.metadata
        case let .userContext(context): context?.customAttributes ?? [:]
        case let .diagnostic(diagnostic): diagnostic.metadata
        }
    }
}
