// TimelineFilter.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

struct TimelineFilter: Equatable {
    let query: String
    let channel: TraceChannel?
    let kind: TraceTimelineItem.Kind?

    init(
        query: String = "",
        channel: TraceChannel? = nil,
        kind: TraceTimelineItem.Kind? = nil
    ) {
        self.query = query
        self.channel = channel
        self.kind = kind
    }

    var isActive: Bool {
        !normalizedQuery.isEmpty || channel != nil || kind != nil
    }

    func searching(_ query: String) -> TimelineFilter {
        TimelineFilter(query: query, channel: channel, kind: kind)
    }

    func selecting(channel: TraceChannel?) -> TimelineFilter {
        TimelineFilter(query: query, channel: channel, kind: kind)
    }

    func selecting(kind: TraceTimelineItem.Kind?) -> TimelineFilter {
        TimelineFilter(query: query, channel: channel, kind: kind)
    }

    func resetting() -> TimelineFilter {
        TimelineFilter()
    }

    func apply(to records: [TraceTimelineItem]) -> [TraceTimelineItem] {
        records.filter(matches)
    }

    func matches(_ item: TraceTimelineItem) -> Bool {
        guard channel.map({ item.channel == $0 }) ?? true,
              kind.map({ item.kind == $0 }) ?? true
        else {
            return false
        }

        guard !normalizedQuery.isEmpty else { return true }
        return searchableText(for: item).localizedCaseInsensitiveContains(normalizedQuery)
    }

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func searchableText(for item: TraceTimelineItem) -> String {
        var values = [
            item.title,
            item.category,
            item.channel.rawValue,
            item.kind.rawValue,
        ]

        if let detail = item.detail {
            values.append(detail)
        }
        if let contextID = item.contextID {
            values.append(contextID)
        }
        if let level = item.level {
            values.append(level.name)
        }

        values.append(contentsOf: item.metadata.keys.sorted().map { key in
            "\(key) \(item.metadata[key]?.description ?? "null")"
        })
        return values.joined(separator: "\n")
    }
}
