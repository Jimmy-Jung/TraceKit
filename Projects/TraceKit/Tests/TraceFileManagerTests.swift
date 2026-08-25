// TraceFileManagerTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

struct TraceFileManagerTests {
    @Test("기록 전에 최대 파일 크기를 확인하여 로그 파일을 회전함")
    func rotatesBeforeAppendingContentThatExceedsLimit() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = TraceFileManager(
            baseDirectory: directory,
            retentionPolicy: TraceFileRetentionPolicy(maxFileSize: 10)
        )

        try await manager.append("123456")
        try await manager.append("abcdef")
        await manager.closeCurrentFile()

        let files = try await manager.allLogFiles()
        try #require(files.count == 2)
        #expect(files.map(\.lastPathComponent).contains { $0.hasSuffix("-0001.log") })
        #expect(try files.map { try Data(contentsOf: $0).count } == [6, 6])
    }

    @Test("단일 대형 로그는 빈 파일 하나에 기록함")
    func allowsSingleOversizedRecord() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = TraceFileManager(
            baseDirectory: directory,
            retentionPolicy: TraceFileRetentionPolicy(maxFileSize: 5)
        )

        try await manager.append("oversized")

        let files = try await manager.allLogFiles()
        try #require(files.count == 1)
        #expect(try Data(contentsOf: files[0]).count == 9)
    }

    @Test("재실행 시 최대 크기에 도달한 당일 파일 다음 번호로 회전함")
    func rotatesFullDailyFileAfterRelaunch() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fullFileURL = directory.appendingPathComponent(todayLogFileName())
        try Data(repeating: 0x41, count: 10).write(to: fullFileURL)
        let manager = TraceFileManager(
            baseDirectory: directory,
            retentionPolicy: TraceFileRetentionPolicy(maxFileSize: 10)
        )

        try await manager.append("B")
        await manager.closeCurrentFile()

        let files = try await manager.allLogFiles()
        try #require(files.count == 2)
        #expect(Set(files.map(\.lastPathComponent)) == Set([
            fullFileURL.lastPathComponent,
            fullFileURL.deletingPathExtension().lastPathComponent + "-0001.log",
        ]))
        #expect(try Set(files.map { try Data(contentsOf: $0).count }) == [1, 10])
    }

    @Test("보관 정리 중 현재 열린 로그 파일을 삭제하지 않음")
    func cleanupPreservesCurrentOpenFile() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = TraceFileManager(
            baseDirectory: directory,
            retentionPolicy: TraceFileRetentionPolicy(retentionDays: 0)
        )

        try await manager.append("active")
        try await manager.cleanup()

        let files = try await manager.allLogFiles()
        try #require(files.count == 1)
        #expect(try String(contentsOf: files[0], encoding: .utf8) == "active")
        await manager.closeCurrentFile()
    }

    @Test("파일 목적지는 최초 로그에서 오래된 파일을 즉시 정리함")
    func destinationStartsCleanupOnFirstLog() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let expiredFileURL = directory.appendingPathComponent("expired.log")
        try Data("expired".utf8).write(to: expiredFileURL)
        try FileManager.default.setAttributes(
            [.creationDate: Date.distantPast],
            ofItemAtPath: expiredFileURL.path
        )
        let manager = TraceFileManager(
            baseDirectory: directory,
            retentionPolicy: TraceFileRetentionPolicy(retentionDays: 1)
        )
        let destination = FileTraceDestination(fileManager: manager, bufferSize: 1)
        let message = TraceMessage(
            level: .info,
            message: "current",
            category: "Test",
            file: #fileID,
            function: #function,
            line: #line
        )

        await destination.log(message)
        await destination.forceFlush()

        #expect(!FileManager.default.fileExists(atPath: expiredFileURL.path))
        #expect(try await manager.allLogFiles().count == 1)
        await manager.closeCurrentFile()
    }

    @Test("자동 정리 시작은 중복 호출되어도 다시 실행하지 않음")
    func autoCleanupStartIsIdempotent() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = TraceFileManager(
            baseDirectory: directory,
            retentionPolicy: TraceFileRetentionPolicy(
                retentionDays: 1,
                cleanupInterval: 0
            )
        )
        await manager.startAutoCleanup()
        let expiredFileURL = directory.appendingPathComponent("expired.log")
        try Data("expired".utf8).write(to: expiredFileURL)
        try FileManager.default.setAttributes(
            [.creationDate: Date.distantPast],
            ofItemAtPath: expiredFileURL.path
        )

        await manager.startAutoCleanup()

        #expect(FileManager.default.fileExists(atPath: expiredFileURL.path))
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("tracekit-files-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

private func todayLogFileName() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    return "log-\(formatter.string(from: Date())).log"
}
