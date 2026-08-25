// JSONTraceFormatter.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// JSON 형식 로그 포맷터
/// - Note: Datadog, ELK 등 로그 분석 시스템 연동용
///
/// 날짜는 값 타입 `Date.ISO8601FormatStyle`로 변환합니다.
/// `ISO8601DateFormatter`(참조 타입)를 저장하면 `nonisolated(unsafe)`가 필요한데
/// 이 문법은 Swift 5.10 도입이라 5.9 툴체인 지원(§4.7)을 깨뜨립니다.
public struct JSONTraceFormatter: TraceFormatter {
    /// JSON 들여쓰기 여부
    public let prettyPrint: Bool

    private let dateStyle: Date.ISO8601FormatStyle

    public init(prettyPrint: Bool = false) {
        self.prettyPrint = prettyPrint
        dateStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    }

    public func format(_ message: TraceMessage) -> String {
        var logDictionary: [String: Any] = [
            "id": message.id.uuidString,
            "timestamp": message.timestamp.formatted(dateStyle),
            "level": message.level.name,
            "levelValue": message.level.rawValue,
            "category": message.category,
            "message": message.message,
            "file": message.fileName,
            "function": message.function,
            "line": message.line,
        ]

        if let contextID = message.contextID {
            logDictionary["contextId"] = contextID.rawValue
        }

        if let metadata = message.metadata {
            logDictionary["metadata"] = metadata.mapValues(\.anyValue)
        }

        if let userContext = message.userContext {
            logDictionary["context"] = userContext.toDictionary()
        }

        do {
            let jsonData = try JSONSerialization.data(
                withJSONObject: logDictionary,
                options: prettyPrint ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
            )
            return String(data: jsonData, encoding: .utf8) ?? "{}"
        } catch {
            return "{\"error\": \"Failed to serialize log message\"}"
        }
    }
}
