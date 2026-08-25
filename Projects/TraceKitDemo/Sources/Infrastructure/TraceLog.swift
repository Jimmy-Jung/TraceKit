// TraceLog.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

/// 동기 문맥용 fire-and-forget 래퍼 — **호출부가 Task를 소유한다**
///
/// 코어는 정적 async API 하나만 노출하고 fire-and-forget 오버로드를 두지 않는다(§4.3).
/// 동기 콜백·버튼 핸들러처럼 `await`을 쓸 수 없는 자리는 이렇게 호출부가 Task를 소유한다.
///
/// ## 순서 보존
/// 매 호출마다 `Task {}`를 새로 만들면 **호출 순서가 보장되지 않는다**.
/// breadcrumb 시퀀스처럼 순서가 의미인 데모에서는 치명적이므로,
/// 직전 Task의 완료를 기다리는 단일 체인으로 직렬화한다 —
/// 코어 Router의 ordered lane과 같은 방식이다.
///
/// 클라이언트가 이 파일을 복사해 쓸 때도 같은 이유로 체인을 유지할 것.
@MainActor
enum TraceLog {
    /// 가장 최근에 등록된 작업. 새 작업은 이 작업의 완료를 먼저 기다린다.
    private static var tail: Task<Void, Never>?

    static func verbose(
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .verbose, message, category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line)
    }

    static func debug(
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .debug, message, category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line)
    }

    static func info(
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .info, message, category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line)
    }

    static func warning(
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .warning, message, category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line)
    }

    static func error(
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .error, message, category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line)
    }

    static func fatal(
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        log(level: .fatal, message, category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line)
    }

    static func log(
        level: TraceLevel,
        _ message: String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        enqueue {
            await TraceKit.log(
                level: level, message, category: category, contextID: contextID,
                metadata: metadata, file: file, function: function, line: line
            )
        }
    }

    /// 에러를 타입 그대로 기록한다.
    static func record(
        _ error: any Error,
        severity: TraceLevel = .error,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:],
        file: String = #file,
        function: String = #function,
        line: Int = #line
    ) {
        enqueue {
            await TraceKit.record(
                error, severity: severity, category: category, contextID: contextID,
                metadata: metadata, file: file, function: function, line: line
            )
        }
    }

    /// 분석 이벤트를 기록한다.
    static func track(
        _ name: String,
        contextID: TraceContextID? = nil,
        properties: [String: TraceMetadataValue] = [:]
    ) {
        enqueue {
            await TraceKit.track(name, contextID: contextID, properties: properties)
        }
    }

    // MARK: - Private

    private static func enqueue(_ work: @escaping @Sendable () async -> Void) {
        let previous = tail
        tail = Task {
            await previous?.value
            await work()
        }
    }
}
