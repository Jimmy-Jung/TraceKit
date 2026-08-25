// TraceFileManager.swift
// TraceKit
//
// Created by jimmy on 2025-12-15.

import Foundation

/// 로그 파일 관리자
/// - Note: 파일 생성, 삭제, 보관 기간 관리
public actor TraceFileManager {
    /// 로그 파일 기본 디렉토리
    private let baseDirectory: URL

    /// 보관 정책
    private let retentionPolicy: TraceFileRetentionPolicy

    /// 현재 로그 파일 URL
    private var currentLogFileURL: URL?

    /// 현재 파일 핸들
    private var fileHandle: FileHandle?

    /// 현재 파일 크기
    private var currentFileSize: Int = 0

    /// 날짜 포맷터
    private let dateFormatter: DateFormatter

    /// 자동 정리 태스크
    private var cleanupTask: Task<Void, Never>?

    /// 자동 정리 시작 여부
    private var isAutoCleanupStarted = false

    /// 파일 매니저
    private let fm = FileManager.default

    public init(
        baseDirectory: URL? = nil,
        retentionPolicy: TraceFileRetentionPolicy = .default
    ) {
        if let baseDirectory = baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            // 플랫폼별 적절한 로그 디렉토리 설정
            #if os(iOS) || os(tvOS) || os(visionOS)
                let cachesDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
                self.baseDirectory = cachesDir.appendingPathComponent("Logs", isDirectory: true)
            #elseif os(macOS)
                // macOS: ~/Library/Logs/BundleIdentifier/
                let logsDir = fm.urls(for: .libraryDirectory, in: .userDomainMask).first!
                    .appendingPathComponent("Logs", isDirectory: true)
                let bundleId = Bundle.main.bundleIdentifier ?? "com.logger"
                self.baseDirectory = logsDir.appendingPathComponent(bundleId, isDirectory: true)
            #elseif os(watchOS)
                // watchOS: 제한된 저장 공간, 문서 디렉토리 사용
                let docsDir = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
                self.baseDirectory = docsDir.appendingPathComponent("Logs", isDirectory: true)
            #else
                // 기타 플랫폼: Caches 디렉토리
                let cachesDir = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
                self.baseDirectory = cachesDir.appendingPathComponent("Logs", isDirectory: true)
            #endif
        }

        self.retentionPolicy = retentionPolicy

        dateFormatter = DateFormatter()
        dateFormatter.dateFormat = retentionPolicy.dateFormat

        // 디렉토리 생성
        try? fm.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
    }

    /// 로그 내용 추가
    public func append(_ content: String) throws {
        guard let data = content.data(using: .utf8) else {
            throw LogFileError.encodingFailed
        }

        let fileURL = try getOrCreateCurrentLogFile(incomingByteCount: data.count)

        if fileHandle == nil {
            fileHandle = try FileHandle(forWritingTo: fileURL)
            fileHandle?.seekToEndOfFile()
        }

        fileHandle?.write(data)
        currentFileSize += data.count

        // 파일 크기 초과 시 새 파일 생성
        if currentFileSize >= retentionPolicy.maxFileSize {
            closeCurrentFile()
        }
    }

    /// 모든 로그 파일 목록
    public func allLogFiles() throws -> [URL] {
        let files = try fm.contentsOfDirectory(
            at: baseDirectory,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )

        return files
            .filter { $0.pathExtension == retentionPolicy.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// 보관 기간 지난 파일 정리
    public func cleanup() throws {
        let files = try allLogFiles()
        let currentFileURL = currentLogFileURL?.standardizedFileURL
        let cutoffDate = Calendar.current.date(
            byAdding: .day,
            value: -retentionPolicy.retentionDays,
            to: Date()
        )!

        var totalSize = 0
        var filesToDelete: [URL] = []

        for file in files {
            let attributes = try fm.attributesOfItem(atPath: file.path)
            let creationDate = attributes[.creationDate] as? Date ?? Date.distantPast
            let fileSize = attributes[.size] as? Int ?? 0

            // 보관 기간 초과
            if creationDate < cutoffDate,
               file.standardizedFileURL != currentFileURL {
                filesToDelete.append(file)
                continue
            }

            totalSize += fileSize
        }

        // 전체 크기 초과 시 오래된 파일부터 삭제
        if let maxTotalSize = retentionPolicy.maxTotalSize {
            let sortedFiles = files.sorted { file1, file2 in
                let date1 = (try? fm.attributesOfItem(atPath: file1.path)[.creationDate] as? Date) ?? Date()
                let date2 = (try? fm.attributesOfItem(atPath: file2.path)[.creationDate] as? Date) ?? Date()
                return date1 < date2
            }

            var currentTotal = totalSize
            for file in sortedFiles {
                if currentTotal <= maxTotalSize { break }
                if file.standardizedFileURL != currentFileURL,
                   !filesToDelete.contains(file) {
                    let fileSize = (try? fm.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
                    filesToDelete.append(file)
                    currentTotal -= fileSize
                }
            }
        }

        // 파일 삭제
        for file in filesToDelete {
            try? fm.removeItem(at: file)
        }
    }

    /// 로그 파일 내보내기 (특정 기간)
    public func exportLogs(from startDate: Date, to endDate: Date) throws -> URL {
        let files = try allLogFiles()
        let exportDir = fm.temporaryDirectory.appendingPathComponent("LogExport-\(UUID().uuidString)")
        try fm.createDirectory(at: exportDir, withIntermediateDirectories: true)

        for file in files {
            let attributes = try fm.attributesOfItem(atPath: file.path)
            guard let creationDate = attributes[.creationDate] as? Date,
                  creationDate >= startDate && creationDate <= endDate
            else {
                continue
            }

            let destination = exportDir.appendingPathComponent(file.lastPathComponent)
            try fm.copyItem(at: file, to: destination)
        }

        return exportDir
    }

    /// 자동 정리 시작
    public func startAutoCleanup() {
        guard !isAutoCleanupStarted else { return }
        isAutoCleanupStarted = true
        try? cleanup()

        guard retentionPolicy.cleanupInterval > 0 else { return }
        let cleanupInterval = retentionPolicy.cleanupInterval
        cleanupTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(cleanupInterval * 1_000_000_000))
                guard !Task.isCancelled else { break }
                guard let self else { break }
                try? await self.cleanup()
            }
        }
    }

    /// 자동 정리 중지
    public func stopAutoCleanup() {
        cleanupTask?.cancel()
        cleanupTask = nil
        isAutoCleanupStarted = false
    }

    /// 현재 파일 닫기
    public func closeCurrentFile() {
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
        currentLogFileURL = nil
        currentFileSize = 0
    }

    // MARK: - Private

    private func getOrCreateCurrentLogFile(incomingByteCount: Int) throws -> URL {
        let today = dateFormatter.string(from: Date())
        if let currentLogFileURL,
           rotationIndex(for: currentLogFileURL, date: today) == nil {
            closeCurrentFile()
        }

        if currentLogFileURL == nil {
            try openLatestLogFile(for: today)
        }

        if currentFileSize > 0,
           currentFileSize + incomingByteCount > retentionPolicy.maxFileSize {
            closeCurrentFile()
            try openNextLogFile(for: today)
        }

        guard let currentLogFileURL else {
            throw LogFileError.fileNotFound
        }
        return currentLogFileURL
    }

    private func openLatestLogFile(for date: String) throws {
        let files = try allLogFiles()
        let latestIndex = files.compactMap { rotationIndex(for: $0, date: date) }.max()
        let fileURL = logFileURL(for: date, rotationIndex: latestIndex ?? 0)
        try openLogFile(at: fileURL)
    }

    private func openNextLogFile(for date: String) throws {
        let files = try allLogFiles()
        let nextIndex = (files.compactMap { rotationIndex(for: $0, date: date) }.max() ?? -1) + 1
        try openLogFile(at: logFileURL(for: date, rotationIndex: nextIndex))
    }

    private func openLogFile(at fileURL: URL) throws {
        if !fm.fileExists(atPath: fileURL.path) {
            guard fm.createFile(atPath: fileURL.path, contents: nil) else {
                throw LogFileError.writeFailed
            }
        }

        currentLogFileURL = fileURL
        currentFileSize = (try fm.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
    }

    private func logFileURL(for date: String, rotationIndex: Int) -> URL {
        let suffix = rotationIndex == 0 ? "" : String(format: "-%04d", rotationIndex)
        let fileName = "log-\(date)\(suffix).\(retentionPolicy.fileExtension)"
        return baseDirectory.appendingPathComponent(fileName)
    }

    private func rotationIndex(for fileURL: URL, date: String) -> Int? {
        let baseName = "log-\(date)"
        let fileName = fileURL.deletingPathExtension().lastPathComponent
        if fileName == baseName { return 0 }

        let prefix = baseName + "-"
        guard fileName.hasPrefix(prefix) else { return nil }
        return Int(fileName.dropFirst(prefix.count))
    }

    deinit {
        cleanupTask?.cancel()
    }
}

// MARK: - Errors

public enum LogFileError: Error {
    case encodingFailed
    case fileNotFound
    case writeFailed
}
