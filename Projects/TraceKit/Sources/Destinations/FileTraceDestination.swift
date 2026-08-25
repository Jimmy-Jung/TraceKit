// FileTraceDestination.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 파일 출력 로그 목적지
///
/// TraceKit이 직접 I/O를 소유하는 유일한 로그 목적지입니다.
/// 디스크 쓰기 횟수를 줄이기 위한 내부 라인 버퍼를 가지며,
/// ``flush()``에서 남은 내용을 강제로 기록합니다.
public actor FileTraceDestination: TraceLogDestination {
    public nonisolated let identifier: String

    private let formatter: TraceFormatter
    private let fileManager: TraceFileManager

    /// 디스크 쓰기 전 모아 두는 라인 버퍼
    private var lines: [String] = []

    /// 이 개수에 도달하면 즉시 디스크에 기록한다.
    private let writeThreshold: Int

    private var didStartAutoCleanup = false

    public init(
        identifier: String = "file",
        formatter: TraceFormatter = JSONTraceFormatter(),
        fileManager: TraceFileManager,
        writeThreshold: Int = 10
    ) {
        self.identifier = identifier
        self.formatter = formatter
        self.fileManager = fileManager
        self.writeThreshold = max(writeThreshold, 1)
    }

    public func log(_ message: TraceMessage) async {
        await startAutoCleanupIfNeeded()

        lines.append(formatter.format(message))

        guard lines.count >= writeThreshold else { return }
        await writeBufferedLines()
    }

    public func flush() async {
        await startAutoCleanupIfNeeded()
        await writeBufferedLines()
    }

    /// 대기 중인 라인 수 — 테스트 검증용
    public var pendingLineCount: Int { lines.count }

    // MARK: - Private

    private func writeBufferedLines() async {
        guard !lines.isEmpty else { return }

        let content = lines.joined(separator: "\n") + "\n"
        lines.removeAll()

        do {
            try await fileManager.append(content)
        } catch {
            fputs("[FileTraceDestination] 로그 파일 기록 실패: \(error)\n", stderr)
        }
    }

    private func startAutoCleanupIfNeeded() async {
        guard !didStartAutoCleanup else { return }
        didStartAutoCleanup = true
        await fileManager.startAutoCleanup()
    }
}
