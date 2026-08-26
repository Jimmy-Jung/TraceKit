// TraceKitStaticAPI.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 정적 async API — 유일한 호출 표면
///
/// 모든 진입점이 조기 필터(H-4)와 pending replay(H-3)를 공유합니다.
///
/// - `@autoclosure` 메시지는 ``TraceFilterSnapshot``으로 **레벨·카테고리 판정을 통과한 뒤에만**
///   평가됩니다. 로그가 꺼져 있으면 비싼 문자열 보간이 실행되지 않습니다.
/// - `buildAsShared()` 이전 호출은 버려지지 않고 pending 버퍼에 쌓였다가
///   build 시점에 원래 순서로 재생됩니다.
public extension TraceKit {
    // MARK: - 로깅

    nonisolated static func log(
        level: TraceLevel,
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        guard TraceFilterSnapshot.shared.allows(level: level, category: category) else { return }

        let traceMessage = TraceMessage(
            level: level,
            message: message(),
            category: category,
            contextID: contextID,
            metadata: metadata,
            file: file,
            function: function,
            line: line
        )

        if let instance = await sharedInstance() {
            await instance.submit(traceMessage)
        } else {
            await bufferUntilConfigured(.log(traceMessage))
        }
    }

    nonisolated static func verbose(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .verbose, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    nonisolated static func debug(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .debug, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    nonisolated static func info(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .info, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    nonisolated static func warning(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .warning, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    nonisolated static func error(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .error, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    nonisolated static func fatal(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .fatal, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    // MARK: - 에러

    nonisolated static func record(
        _ error: any Error,
        severity: TraceLevel = .error,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        if let instance = await sharedInstance() {
            await instance.record(
                error, severity: severity, category: category, contextID: contextID,
                metadata: metadata, file: file, function: function, line: line
            )
        } else {
            await bufferUntilConfigured(.error(TraceError(
                error: error,
                severity: severity,
                category: category,
                contextID: contextID,
                metadata: metadata,
                file: file,
                function: function,
                line: line
            )))
        }
    }

    // MARK: - 분석

    nonisolated static func track(
        _ name: String,
        contextID: TraceContextID? = nil,
        properties: [String: TraceMetadataValue] = [:]
    ) async {
        if let instance = await sharedInstance() {
            await instance.track(name, contextID: contextID, properties: properties)
        } else {
            await bufferUntilConfigured(
                .event(name: name, contextID: contextID, properties: properties)
            )
        }
    }

    nonisolated static func trackScreen(
        _ name: String,
        contextID: TraceContextID? = nil,
        screenClass: String? = nil,
        isSensitive: Bool = false,
        properties: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        if let instance = await sharedInstance() {
            await instance.trackScreen(
                name,
                contextID: contextID,
                screenClass: screenClass,
                isSensitive: isSensitive,
                properties: properties,
                file: file,
                function: function,
                line: line
            )
        } else {
            await bufferUntilConfigured(.screenView(
                name: name,
                contextID: contextID,
                screenClass: screenClass,
                isSensitive: isSensitive,
                properties: properties
            ))
        }
    }

    // MARK: - 사용자 컨텍스트

    nonisolated static func setUser(
        id: String?,
        attributes: [String: TraceMetadataValue] = [:]
    ) async {
        if let instance = await sharedInstance() {
            await instance.setUser(id: id, attributes: attributes)
        } else {
            await bufferUntilConfigured(.userContext(id: id, attributes: attributes))
        }
    }

    /// scene 종료 시 해당 화면 컨텍스트를 정리한다.
    ///
    /// `UIScene.didDisconnectNotification` 등 scene 해제 시점에 호출한다.
    nonisolated static func removeScreenContext(for contextID: TraceContextID) async {
        await sharedInstance()?.removeScreenContext(for: contextID)
    }

    // MARK: - 성능

    /// 블록 실행 시간을 측정한다.
    ///
    /// - Note: 공유 인스턴스가 아직 없으면 계측 없이 블록만 실행합니다.
    ///   스팬은 시작·종료가 한 쌍이어야 의미가 있어 pending 재생 대상이 아닙니다.
    @discardableResult
    nonisolated static func measure<T: Sendable>(
        name: String,
        category: String = "Performance",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line,
        operation: @Sendable () async throws -> T
    ) async rethrows -> T {
        guard let instance = await sharedInstance() else {
            return try await operation()
        }

        return try await instance.measure(
            name: name,
            category: category,
            contextID: contextID,
            metadata: metadata,
            file: file,
            function: function,
            line: line,
            operation: operation
        )
    }

    /// 수동 스팬 시작 — `measure`로 감쌀 수 없는 경계에서 사용한다.
    ///
    /// - Note: 공유 인스턴스가 아직 없으면 전달 없이 값만 돌려준다.
    ///   짝이 되는 ``endSpan(_:status:extra:file:function:line:)`` 호출도 무시된다.
    nonisolated static func startSpan(
        name: String,
        category: String = "Performance",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:]
    ) async -> TraceSpanStarted {
        guard let instance = await sharedInstance() else {
            return TraceSpanStarted(
                name: name,
                category: category,
                contextID: contextID,
                metadata: metadata
            )
        }

        return await instance.startSpan(
            name: name,
            category: category,
            contextID: contextID,
            metadata: metadata
        )
    }

    /// 수동 스팬 종료
    nonisolated static func endSpan(
        _ started: TraceSpanStarted,
        status: TraceSpanStatus = .success,
        extra: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await sharedInstance()?.endSpan(
            started,
            status: status,
            extra: extra,
            file: file,
            function: function,
            line: line
        )
    }

    // MARK: - OS 진단

    nonisolated static func record(_ diagnostic: TraceDiagnostic) async {
        if let instance = await sharedInstance() {
            await instance.record(diagnostic)
        } else {
            await bufferUntilConfigured(.diagnostic(diagnostic))
        }
    }

    // MARK: - 운영

    /// 크래시 시그널 핸들러 설치 (명시적 옵트인)
    nonisolated static func installSignalHandlers() async {
        await sharedInstance()?.installSignalHandlers()
    }

    /// 버퍼된 로그를 내보내고 전달 완료를 기다린다.
    nonisolated static func flush() async {
        await sharedInstance()?.flush()
    }

    /// 직전 실행에서 보존된 로그 복구
    nonisolated static func recoverCrashLogs() async -> [TraceMessage]? {
        await sharedInstance()?.recoverCrashLogs() ?? nil
    }

    /// 보존된 크래시 로그 삭제
    nonisolated static func clearCrashLogs() async {
        await sharedInstance()?.clearCrashLogs()
    }

    /// 런타임 설정을 검증 후 적용한다.
    @discardableResult
    nonisolated static func configure(_ configuration: TraceRuntimeConfiguration) async -> Bool {
        await sharedInstance()?.configure(configuration) ?? false
    }
}
