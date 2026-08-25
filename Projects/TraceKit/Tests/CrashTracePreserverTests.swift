// CrashTracePreserverTests.swift
// TraceKitTests
//
// Created by jimmy on 2025-12-15.

import Foundation
import Testing
@testable import TraceKit
#if os(macOS)
import Darwin
#endif

// MARK: - CrashTracePreserver Tests

struct CrashTracePreserverTests {
    // MARK: - Creation Tests

    @Test("기본 보존 개수 설정")
    func defaultPreserveCount() async {
        // Given & When
        let preserver = CrashTracePreserver(preserveCount: 50)

        // Then
        #expect(preserver.preserveCount == 50)
    }

    // MARK: - Record Tests

    @Test("로그 기록")
    func recordLog() async {
        // Given
        let preserver = CrashTracePreserver(preserveCount: 10)
        let message = createTestMessage(level: .error, message: "Error occurred")

        // When
        await preserver.record(message)

        // Then
        let count = await preserver.count
        #expect(count == 1)
    }

    @Test("여러 로그 기록")
    func recordMultipleLogs() async {
        // Given
        let preserver = CrashTracePreserver(preserveCount: 10)

        // When
        for i in 0 ..< 5 {
            await preserver.record(createTestMessage(level: .info, message: "Log \(i)"))
        }

        // Then
        let count = await preserver.count
        #expect(count == 5)
    }

    @Test("보존 개수 초과 시 오래된 로그 삭제")
    func overwritesOldLogsWhenFull() async {
        // Given
        let preserver = CrashTracePreserver(preserveCount: 3)

        // When
        for i in 0 ..< 5 {
            await preserver.record(createTestMessage(level: .info, message: "Log \(i)"))
        }

        // Then
        let logs = await preserver.currentLogs()
        #expect(logs.count == 3)

        // 최신 3개 (Log 2, 3, 4)만 남아야 함
        #expect(logs[0].message == "Log 2")
        #expect(logs[2].message == "Log 4")
    }

    // MARK: - Current Logs Tests

    @Test("현재 로그 확인")
    func currentLogs() async {
        // Given
        let preserver = CrashTracePreserver(preserveCount: 10)
        await preserver.record(createTestMessage(level: .error, message: "Error 1"))
        await preserver.record(createTestMessage(level: .warning, message: "Warning 1"))

        // When
        let logs = await preserver.currentLogs()

        // Then
        #expect(logs.count == 2)
        #expect(logs[0].message == "Error 1")
        #expect(logs[1].message == "Warning 1")
    }

    // MARK: - Persist & Recover Tests

    @Test("크래시 마커가 없는 정상 종료 스냅샷은 복구하지 않음")
    func normalSnapshotWithoutCrashMarkerIsNotRecovered() async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_crash_logs_\(UUID().uuidString).json")
        let writer = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        await writer.record(createTestMessage(level: .error, message: "Normal log"))
        await writer.cleanup()

        let reader = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)
        let recovered = try await reader.recover()

        #expect(recovered == nil)

        await reader.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        try? FileManager.default.removeItem(
            at: tempURL.deletingPathExtension().appendingPathExtension("mmap")
        )
    }

    // MARK: - Clear Tests

    @Test("클리어 후 빈 상태")
    func clearMakesEmpty() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_crash_logs_clear_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        await preserver.record(createTestMessage(level: .error, message: "Error"))
        try await preserver.persist()

        // When
        try await preserver.clear()

        // Then
        let count = await preserver.count
        #expect(count == 0)

        let recovered = try await preserver.recover()
        #expect(recovered == nil)

        // Cleanup
        try? FileManager.default.removeItem(at: tempURL)
    }

    // MARK: - Recover Without Persist Tests

    @Test("저장 없이 복구 시 nil")
    func recoverWithoutPersistReturnsNil() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nonexistent_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        // When
        let recovered = try await preserver.recover()

        // Then
        #expect(recovered == nil)
    }

    // MARK: - mmap 기반 동기 저장 테스트

    @Test("persistSync 호출 시 크래시 마커 기록")
    func persistSyncWritesCrashMarker() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_crash_mmap_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        await preserver.record(createTestMessage(level: .fatal, message: "Critical crash"))

        // When
        preserver.persistSync()

        // 약간의 지연 (mmap msync 시간 확보)
        try? await Task.sleep(nanoseconds: 100_000_000) // 0.1초

        // Then
        let hasCrash = preserver.hasCrashData()
        #expect(hasCrash)

        // Cleanup
        await preserver.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("hasCrashData는 크래시 마커 확인")
    func hasCrashDataDetectsMarker() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_crash_detect_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        // When (크래시 전)
        let beforeCrash = preserver.hasCrashData()

        // When (크래시 후)
        preserver.persistSync()
        try? await Task.sleep(nanoseconds: 100_000_000)
        let afterCrash = preserver.hasCrashData()

        // Then
        #expect(!beforeCrash)
        #expect(afterCrash)

        // Cleanup
        await preserver.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("clearMmapData는 크래시 마커 제거")
    func clearMmapDataRemovesMarker() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_crash_clear_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        preserver.persistSync()
        try? await Task.sleep(nanoseconds: 100_000_000)

        // When
        preserver.clearMmapData()
        try? await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let hasCrash = preserver.hasCrashData()
        #expect(!hasCrash)

        // Cleanup
        await preserver.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("크래시 마커가 있는 스냅샷은 한 번만 복구함")
    func recoversMarkedSnapshotExactlyOnce() async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_crash_recover_\(UUID().uuidString).json")
        let writer = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        await writer.record(createTestMessage(level: .fatal, message: "Fatal error"))
        writer.persistSync()
        await writer.cleanup()

        let reader = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)
        let firstRecovery = try await reader.recover()
        let secondRecovery = try await reader.recover()

        #expect(firstRecovery?.map(\.message) == ["Fatal error"])
        #expect(secondRecovery == nil)
        #expect(!reader.hasCrashData())
        #expect(!FileManager.default.fileExists(atPath: tempURL.path))

        await reader.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("복구 전 시작 로그가 이전 크래시 스냅샷을 덮어쓰지 않음")
    func pendingCrashSnapshotIsNotOverwrittenBeforeRecovery() async throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_pending_crash_\(UUID().uuidString).json")
        let writer = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)
        await writer.record(createTestMessage(level: .fatal, message: "Crash log"))
        writer.persistSync()
        await writer.cleanup()

        let reader = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)
        await reader.record(createTestMessage(level: .info, message: "Startup log"))
        let recovered = try await reader.recover()

        #expect(recovered?.map(\.message) == ["Crash log"])
        #expect(await reader.currentLogs().map(\.message) == ["Startup log"])

        await reader.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        try? FileManager.default.removeItem(
            at: tempURL.deletingPathExtension().appendingPathExtension("mmap")
        )
    }

    @Test("cleanup은 mmap 리소스 정리")
    func cleanupReleasesMmapResources() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_cleanup_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        preserver.persistSync()
        try? await Task.sleep(nanoseconds: 100_000_000)

        // When
        await preserver.cleanup()

        // Then
        // cleanup 후에는 hasCrashData가 false (mmap이 해제됨)
        let hasCrash = preserver.hasCrashData()
        #expect(!hasCrash)

        // Cleanup
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("여러 번 persistSync 호출 안전성")
    func multiplePersistSyncCallsAreSafe() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_multiple_sync_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        // When
        for _ in 0 ..< 10 {
            preserver.persistSync()
        }

        try? await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let hasCrash = preserver.hasCrashData()
        #expect(hasCrash)

        // Cleanup
        await preserver.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("동시 persistSync 호출 스레드 안전성")
    func concurrentPersistSyncCallsAreThreadSafe() async throws {
        // Given
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_concurrent_sync_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        // When - 동시에 여러 스레드에서 호출
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 5 {
                group.addTask {
                    preserver.persistSync()
                }
            }
        }

        try? await Task.sleep(nanoseconds: 100_000_000)

        // Then
        let hasCrash = preserver.hasCrashData()
        #expect(hasCrash)

        // Cleanup
        await preserver.cleanup()
        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    @Test("cleanup과 persistSync 동시 호출 스레드 안전성")
    func concurrentCleanupAndPersistSyncAreThreadSafe() async {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_concurrent_cleanup_\(UUID().uuidString).json")
        let preserver = CrashTracePreserver(preserveCount: 10, storageURL: tempURL)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 20 {
                group.addTask {
                    preserver.persistSync()
                }
            }
            group.addTask {
                await preserver.cleanup()
            }
        }

        #expect(!preserver.hasCrashData())

        try? FileManager.default.removeItem(at: tempURL)
        let mmapURL = tempURL.deletingPathExtension().appendingPathExtension("mmap")
        try? FileManager.default.removeItem(at: mmapURL)
    }

    #if os(macOS)
    @Test("signal handler는 마커 기록 후 원 signal로 종료")
    func signalHandlerPreservesNativeTermination() throws {
        let markerURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_signal_handler_\(UUID().uuidString).mmap")
        let previousHandlerURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_previous_signal_handler_\(UUID().uuidString).marker")
        _ = FileManager.default.createFile(atPath: markerURL.path, contents: Data(count: 64))
        _ = FileManager.default.createFile(atPath: previousHandlerURL.path, contents: Data(count: 64))
        defer {
            try? FileManager.default.removeItem(at: markerURL)
            try? FileManager.default.removeItem(at: previousHandlerURL)
        }

        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let buildFiles = FileManager.default.enumerator(
            at: packageRoot.appendingPathComponent(".build"),
            includingPropertiesForKeys: [.isExecutableKey]
        )
        let helperURL = try #require(
            buildFiles?.compactMap { $0 as? URL }.first {
                $0.lastPathComponent == "TraceKitSignalHandlerTestHelper"
                    && (try? $0.resourceValues(forKeys: [.isExecutableKey]).isExecutable) == true
            }
        )
        let process = Process()
        process.executableURL = helperURL
        process.arguments = [markerURL.path, previousHandlerURL.path]
        try process.run()
        process.waitUntilExit()

        #expect(process.terminationReason == .uncaughtSignal)
        #expect(process.terminationStatus == SIGABRT)

        let marker = try Data(contentsOf: markerURL)
        #expect(String(decoding: marker.prefix(6), as: UTF8.self) == "CRASH\n")
        let previousMarker = try Data(contentsOf: previousHandlerURL)
        #expect(String(decoding: previousMarker.prefix(9), as: UTF8.self) == "PREVIOUS\n")
    }
    #endif

    // MARK: - Helper

    private func createTestMessage(
        level: TraceLevel,
        message: String
    ) -> TraceMessage {
        TraceMessage(
            level: level,
            message: message,
            category: "Test",
            file: #file,
            function: #function,
            line: #line
        )
    }
}
