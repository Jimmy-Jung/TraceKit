// CrashTracePreserver.swift
// TraceKit
//
// Created by jimmy on 2025-12-15.

import Foundation

/// mmap 리소스와 동기 접근을 하나의 안정적인 reference에 보관합니다.
private final class CrashMmapStorage: @unchecked Sendable {
    private static let crashMarker = Array("CRASH\n".utf8)

    private let lock = NSLock()
    private let size: Int
    private var pointer: UnsafeMutableRawPointer?
    private var fileDescriptor: Int32 = -1
    private var isReservedForSignalHandler = false

    init(storageURL: URL, size: Int) {
        self.size = size

        let mmapPath = storageURL.deletingPathExtension()
            .appendingPathExtension("mmap")
            .path
        let descriptor = open(mmapPath, O_RDWR | O_CREAT, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else {
            print("Failed to open mmap file")
            return
        }

        guard ftruncate(descriptor, off_t(size)) == 0 else {
            close(descriptor)
            print("Failed to resize mmap file")
            return
        }

        let mappedPointer = mmap(
            nil,
            size,
            PROT_READ | PROT_WRITE,
            MAP_SHARED,
            descriptor,
            0
        )
        guard mappedPointer != MAP_FAILED else {
            close(descriptor)
            print("Failed to mmap")
            return
        }

        pointer = mappedPointer
        fileDescriptor = descriptor
    }

    deinit {
        lock.lock()
        if !isReservedForSignalHandler {
            cleanupLocked()
        }
        lock.unlock()
    }

    func persistCrashMarker() {
        lock.lock()
        defer { lock.unlock() }
        guard let pointer, fileDescriptor >= 0 else { return }

        Self.crashMarker.withUnsafeBytes { markerBytes in
            guard let markerAddress = markerBytes.baseAddress else { return }
            memcpy(pointer, markerAddress, min(markerBytes.count, size))
        }
        msync(pointer, size, MS_SYNC)
    }

    func hasCrashData() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let pointer else { return false }

        let buffer = pointer.assumingMemoryBound(to: UInt8.self)
        return Self.crashMarker.enumerated().allSatisfy { index, byte in
            buffer[index] == byte
        }
    }

    func clearCrashData() {
        lock.lock()
        defer { lock.unlock() }
        guard let pointer else { return }

        memset(pointer, 0, size)
        msync(pointer, size, MS_SYNC)
    }

    func reserveForSignalHandler() -> (pointer: UnsafeMutableRawPointer, size: Int)? {
        lock.lock()
        defer { lock.unlock() }
        guard let pointer else { return nil }

        isReservedForSignalHandler = true
        return (pointer, size)
    }

    func cleanup() {
        lock.lock()
        defer { lock.unlock() }
        guard !isReservedForSignalHandler else { return }
        cleanupLocked()
    }

    private func cleanupLocked() {
        if let pointer {
            munmap(pointer, size)
            self.pointer = nil
        }
        if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
    }
}

/// 크래시 로그 보존기
/// - Note: 크래시 직전 로그를 저장하고 다음 실행 시 복구
public actor CrashTracePreserver {
    /// 링 버퍼 (최근 N개 로그 보관)
    private var ringBuffer: RingBuffer<TraceMessage>

    /// 보존할 로그 수
    public nonisolated let preserveCount: Int

    /// 저장 파일 URL
    private let storageURL: URL

    /// 파일 매니저
    private let fm = FileManager.default

    /// JSON 인코더/디코더
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    /// mmap 리소스. 내부 lock으로 모든 동기 접근을 직렬화합니다.
    private nonisolated let mmapStorage: CrashMmapStorage

    public init(
        preserveCount: Int = 50,
        storageURL: URL? = nil
    ) {
        self.preserveCount = preserveCount
        ringBuffer = RingBuffer(capacity: preserveCount)

        let resolvedStorageURL: URL
        if let storageURL {
            resolvedStorageURL = storageURL
        } else {
            let cachesDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
            resolvedStorageURL = cachesDir.appendingPathComponent("crash_logs.json")
        }
        self.storageURL = resolvedStorageURL
        mmapStorage = CrashMmapStorage(
            storageURL: resolvedStorageURL,
            size: 1024 * 1024
        )
    }

    /// 로그 기록
    public func record(_ message: TraceMessage) {
        ringBuffer.append(message)

        // 최근 로그를 즉시 스냅샷으로 남겨야 다음 실행에서 실제 복구가 가능하다.
        try? persist()
    }

    /// 현재 버퍼를 파일에 저장 (크래시 전 호출)
    public func persist() throws {
        let messages = ringBuffer.toArray()
        guard !messages.isEmpty else { return }

        let data = try encoder.encode(messages)
        try data.write(to: storageURL, options: .atomic)
    }

    /// 저장된 로그 복구 (앱 시작 시 호출)
    public func recover() throws -> [TraceMessage]? {
        // 먼저 mmap 크래시 데이터 확인
        if hasCrashData() {
            print("⚠️ Crash detected via mmap")
            clearMmapData()
            // mmap에는 최소 정보만 있으므로 일반 파일도 확인
        }

        guard fm.fileExists(atPath: storageURL.path) else {
            return nil
        }

        let data = try Data(contentsOf: storageURL)
        let messages = try decoder.decode([TraceMessage].self, from: data)

        return messages.isEmpty ? nil : messages
    }

    /// 저장된 로그 삭제
    public func clear() throws {
        if fm.fileExists(atPath: storageURL.path) {
            try fm.removeItem(at: storageURL)
        }
        ringBuffer.clear()
        clearMmapData()
    }

    /// 리소스 정리 (수동 호출 필요)
    public func cleanup() {
        mmapStorage.cleanup()
    }

    /// 현재 preserver의 mmap 포인터로 시그널 핸들러를 설치
    public func installSignalHandlers() {
        guard let region = mmapStorage.reserveForSignalHandler() else { return }
        Self.registerSignalHandlersUnsafe(mmapPtr: region.pointer, mmapSize: region.size)
    }

    /// 현재 버퍼 내용 확인
    public func currentLogs() -> [TraceMessage] {
        ringBuffer.toArray()
    }

    /// 현재 버퍼 크기
    public var count: Int {
        ringBuffer.currentCount
    }

    /// 동기적으로 크래시 마커 저장
    /// - Note: 내부 lock으로 동시 호출과 cleanup 경쟁을 방지합니다.
    public nonisolated func persistSync() {
        mmapStorage.persistCrashMarker()
    }

    /// mmap에 저장된 크래시 정보 확인
    public nonisolated func hasCrashData() -> Bool {
        mmapStorage.hasCrashData()
    }

    /// mmap 데이터 클리어
    public nonisolated func clearMmapData() {
        mmapStorage.clearCrashData()
    }
}

// MARK: - Signal Handler 등록

public extension CrashTracePreserver {
    /// 크래시 시그널 핸들러 등록
    /// - Note: SIGABRT, SIGSEGV 등 처리
    /// - Parameter preserver: 크래시 로그를 저장할 preserver
    static func registerSignalHandlers(preserver _: CrashTracePreserver) {
        // Actor는 전역 변수로 저장 불가하므로, 약한 참조 사용
        // 실제 프로덕션에서는 전역 mmap 포인터를 직접 사용

        let signals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP]

        for sig in signals {
            signal(sig) { signalNumber in
                // Signal-safe 작업만 수행
                // 1. 크래시 발생 기록 (전역 preserver 접근 필요)
                // 2. 최소한의 정보 저장

                // 주의: 여기서는 preserver에 접근할 수 없음
                // 해결책: 전역 변수나 static 변수 사용

                // 일단 기본 동작으로 종료
                exit(signalNumber)
            }
        }
    }

    /// 전역 preserver를 사용한 Signal Handler 등록
    /// - Note: 더 안전한 방법. mmap 포인터를 직접 사용
    static func registerSignalHandlersUnsafe(
        mmapPtr: UnsafeMutableRawPointer?,
        mmapSize: Int
    ) {
        guard let ptr = mmapPtr else { return }

        // 전역 변수에 저장 (Signal Handler에서 접근)
        crashMmapPtr = ptr
        crashMmapSize = mmapSize

        let signals: [Int32] = [SIGABRT, SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP]

        for sig in signals {
            signal(sig) { signalNumber in
                // Signal-safe 작업
                guard let ptr = crashMmapPtr else {
                    exit(signalNumber)
                }

                // "CRASH" 마커 쓰기
                let marker = "CRASH\n"
                _ = marker.withCString { cstr in
                    memcpy(ptr, cstr, min(6, crashMmapSize))
                }

                // 동기화
                msync(ptr, crashMmapSize, MS_SYNC)

                // 종료
                exit(signalNumber)
            }
        }
    }
}

// MARK: - 전역 변수 (Signal Handler용)

private nonisolated(unsafe) var crashMmapPtr: UnsafeMutableRawPointer?
private nonisolated(unsafe) var crashMmapSize: Int = 0
