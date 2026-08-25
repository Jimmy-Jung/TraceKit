// OSTraceDestination.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import os.log

/// OSLog 출력 로그 목적지
/// - Note: Apple의 통합 로깅 시스템 (Console.app에서 확인 가능)
@available(iOS 14.0, macOS 11.0, tvOS 14.0, watchOS 7.0, *)
public actor OSTraceDestination: TraceLogDestination {
    public nonisolated let identifier: String

    private let logger: os.Logger
    private let formatter: TraceFormatter?

    public init(
        identifier: String = "oslog",
        subsystem: String = Bundle.main.bundleIdentifier ?? "com.tracekit",
        category: String = "default",
        formatter: TraceFormatter? = nil
    ) {
        self.identifier = identifier
        logger = os.Logger(subsystem: subsystem, category: category)
        self.formatter = formatter
    }

    public func log(_ message: TraceMessage) async {
        let formatted = formatter?.format(message) ?? message.message
        logger.log(level: message.level.osLogType, "\(formatted)")
    }

    /// OSLog는 시스템이 소유하므로 별도 flush가 없습니다.
    public func flush() async {}
}

// MARK: - TraceLevel+OSLogType

@available(iOS 14.0, macOS 11.0, tvOS 14.0, watchOS 7.0, *)
private extension TraceLevel {
    var osLogType: OSLogType {
        switch self {
        case .verbose, .debug: return .debug
        case .info: return .info
        case .warning: return .default
        case .error: return .error
        case .fatal: return .fault
        }
    }
}
