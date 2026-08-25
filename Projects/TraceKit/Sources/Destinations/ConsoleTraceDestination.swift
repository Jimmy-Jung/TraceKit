// ConsoleTraceDestination.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 콘솔 출력 로그 목적지
///
/// 레벨·샘플링 필터는 목적지가 아니라 ``DestinationPolicy``가 담당합니다.
/// 목적지는 "어떻게 출력하는가"만 압니다(SRP).
public actor ConsoleTraceDestination: TraceLogDestination {
    public nonisolated let identifier: String

    /// 출력 스트림
    public enum OutputStream: Sendable {
        case stdout
        case stderr
        /// error·fatal은 stderr, 나머지는 stdout
        case auto
    }

    private let formatter: TraceFormatter
    private let outputStream: OutputStream

    public init(
        identifier: String = "console",
        formatter: TraceFormatter = PrettyTraceFormatter.standard,
        outputStream: OutputStream = .auto
    ) {
        self.identifier = identifier
        self.formatter = formatter
        self.outputStream = outputStream
    }

    public func log(_ message: TraceMessage) async {
        let formatted = formatter.format(message)

        switch outputStream {
        case .stdout:
            print(formatted)
        case .stderr:
            fputs("\(formatted)\n", stderr)
        case .auto:
            if message.level >= .error {
                fputs("\(formatted)\n", stderr)
            } else {
                print(formatted)
            }
        }
    }

    /// 콘솔은 자체 버퍼가 없어 즉시 반환합니다.
    public func flush() async {}
}
