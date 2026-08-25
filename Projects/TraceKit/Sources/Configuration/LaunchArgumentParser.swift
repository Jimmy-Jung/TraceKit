// LaunchArgumentParser.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// Launch Argument 파서
///
/// Xcode scheme의 실행 인자를 ``TraceRuntimeConfiguration``으로 변환합니다.
///
/// - Important: 마스킹 스위치(`-disableMasking`)는 런타임 설정에 넣지 않습니다.
///   개인정보 경계는 빌더에서 고정되고 프로세스 수명 동안 불변이어야 하기
///   때문입니다(R-5). 대신 ``isMaskingDisabled(in:)``으로 **빌더 구성 시점에**
///   조회해 ``TracePrivacyPolicy``를 만들 때 반영하세요.
public struct LaunchArgumentParser: Sendable {
    // MARK: - Argument Keys

    private enum ArgumentKey: String {
        case logLevel = "-logLevel"
        case logFilter = "-logFilter"
        case sampleRate = "-sampleRate"
        case bufferSize = "-bufferSize"
        case flushInterval = "-flushInterval"
        case disableDestination = "-disableDestination"

        case enableConsole = "-enableConsole"
        case enableOSLog = "-enableOSLog"
        case enableFile = "-enableFile"
        case enableMasking = "-enableMasking"

        case disableConsole = "-disableConsole"
        case disableOSLog = "-disableOSLog"
        case disableFile = "-disableFile"
        case disableMasking = "-disableMasking"
    }

    // MARK: - Destination Identifiers

    /// 코어 내장 목적지 식별자
    public enum DestinationId: String, Sendable, CaseIterable {
        case console
        case oslog
        case file
    }

    // MARK: - Parse

    /// Launch Argument를 런타임 설정으로 변환
    ///
    /// - Parameters:
    ///   - arguments: 인자 배열
    ///   - base: 인자에 없는 값을 유지할 기준 설정
    /// - Returns: 관련 인자가 하나도 없으면 nil
    public static func parse(
        from arguments: [String] = ProcessInfo.processInfo.arguments,
        base: TraceRuntimeConfiguration = .default
    ) -> TraceRuntimeConfiguration? {
        var hasAnyArgument = false
        var result = base

        let argumentIndex = Dictionary(
            arguments.enumerated().map { ($1, $0) },
            uniquingKeysWith: { _, lastIndex in lastIndex }
        )

        func value(for key: ArgumentKey) -> String? {
            guard let index = argumentIndex[key.rawValue], index + 1 < arguments.count else {
                return nil
            }
            return arguments[index + 1]
        }

        if let raw = value(for: .logLevel), let level = TraceLevel.from(raw) {
            result.minimumLevel = level
            hasAnyArgument = true
        }

        if let raw = value(for: .logFilter) {
            let categories = raw
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            result.enabledCategories = categories.isEmpty ? nil : Set(categories)
            hasAnyArgument = true
        }

        if let raw = value(for: .sampleRate), let rate = Double(raw) {
            var policy = result.defaultPolicy ?? DestinationPolicy()
            policy.sampleRate = min(max(rate, 0.0), 1.0)
            result.defaultPolicy = policy
            hasAnyArgument = true
        }

        let bufferSize = value(for: .bufferSize).flatMap(Int.init)
        let flushInterval = value(for: .flushInterval).flatMap(Double.init)
        if bufferSize != nil || flushInterval != nil {
            result.logBuffering = .bounded(
                maxCount: max(bufferSize ?? 100, 1),
                flushEvery: max(flushInterval ?? 5.0, 0)
            )
            hasAnyArgument = true
        }

        var disabled = result.disabledDestinationIDs
        let disableFlags: [(ArgumentKey, DestinationId)] = [
            (.disableConsole, .console),
            (.disableOSLog, .oslog),
            (.disableFile, .file),
        ]
        let enableFlags: [(ArgumentKey, DestinationId)] = [
            (.enableConsole, .console),
            (.enableOSLog, .oslog),
            (.enableFile, .file),
        ]

        for (key, destination) in disableFlags where arguments.contains(key.rawValue) {
            disabled.insert(destination.rawValue)
            hasAnyArgument = true
        }

        for (key, destination) in enableFlags where arguments.contains(key.rawValue) {
            disabled.remove(destination.rawValue)
            hasAnyArgument = true
        }

        // -disableDestination <identifier> — 코어에 없는 벤더 어댑터도 끌 수 있게 한다
        for (index, argument) in arguments.enumerated()
            where argument == ArgumentKey.disableDestination.rawValue && index + 1 < arguments.count
        {
            disabled.insert(arguments[index + 1])
            hasAnyArgument = true
        }

        result.disabledDestinationIDs = disabled

        guard hasAnyArgument else { return nil }
        return result
    }

    /// 마스킹 비활성화 인자가 있는지 — 빌더에서 privacy policy를 만들 때 조회한다.
    ///
    /// - Important: 빌더는 이 값을 **DEBUG 빌드에서만** 반영한다. Release 바이너리에서
    ///   런치 인자로 마스킹을 끌 수 있으면 로컬 도구로 트리거 가능한 킬스위치가 된다.
    public static func isMaskingDisabled(
        in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        if arguments.contains(ArgumentKey.disableMasking.rawValue) { return true }
        if arguments.contains(ArgumentKey.enableMasking.rawValue) { return false }
        return false
    }

    /// 특정 내장 목적지가 명시적으로 활성/비활성화되었는지
    /// - Returns: 관련 인자가 없으면 nil
    public static func isDestinationEnabled(
        _ destination: DestinationId,
        in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool? {
        let name = destination == .oslog ? "OSLog" : destination.rawValue.capitalized
        if arguments.contains("-disable\(name)") { return false }
        if arguments.contains("-enable\(name)") { return true }
        return nil
    }
}

// MARK: - LaunchArgumentConfigProvider

/// Launch Argument를 제어 평면으로 노출하는 provider
///
/// UI 테스트에서 Firebase 없이 verbose를 강제하는 등, 원격 provider를 대체합니다.
public struct LaunchArgumentConfigProvider: TraceConfigProvider {
    private let arguments: [String]
    private let base: TraceRuntimeConfiguration

    public init(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        base: TraceRuntimeConfiguration = .default
    ) {
        self.arguments = arguments
        self.base = base
    }

    public func configurations() async -> AsyncStream<TraceRuntimeConfiguration> {
        let configuration = LaunchArgumentParser.parse(from: arguments, base: base) ?? base
        return AsyncStream { continuation in
            continuation.yield(configuration)
            continuation.finish()
        }
    }
}
