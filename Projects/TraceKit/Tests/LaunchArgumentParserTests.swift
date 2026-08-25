// LaunchArgumentParserTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("LaunchArgumentParser — 런타임 설정 변환")
struct LaunchArgumentParserTests {
    @Test("관련 인자가 없으면 nil")
    func returnsNilWithoutRelevantArguments() {
        #expect(LaunchArgumentParser.parse(from: ["app", "-unrelated"]) == nil)
    }

    @Test("-logLevel이 최소 레벨을 바꾼다", arguments: [
        ("VERBOSE", TraceLevel.verbose),
        ("debug", .debug),
        ("Info", .info),
        ("WARN", .warning),
        ("ERROR", .error),
        ("FATAL", .fatal),
    ])
    func parsesLogLevel(raw: String, expected: TraceLevel) throws {
        let configuration = try #require(
            LaunchArgumentParser.parse(from: ["app", "-logLevel", raw])
        )
        #expect(configuration.minimumLevel == expected)
    }

    @Test("-logFilter가 카테고리 목록을 만든다")
    func parsesCategoryFilter() throws {
        let configuration = try #require(
            LaunchArgumentParser.parse(from: ["app", "-logFilter", "Network, Auth ,UI"])
        )
        #expect(configuration.enabledCategories == ["Network", "Auth", "UI"])
    }

    @Test("-sampleRate가 기본 정책의 샘플링을 바꾸고 범위로 clamp된다")
    func parsesSampleRateIntoDefaultPolicy() throws {
        let normal = try #require(
            LaunchArgumentParser.parse(from: ["app", "-sampleRate", "0.25"])
        )
        #expect(normal.defaultPolicy?.sampleRate == 0.25)

        let tooHigh = try #require(
            LaunchArgumentParser.parse(from: ["app", "-sampleRate", "5"])
        )
        #expect(tooHigh.defaultPolicy?.sampleRate == 1.0)
    }

    @Test("-bufferSize·-flushInterval이 로그 버퍼링을 만든다")
    func parsesLogBuffering() throws {
        let configuration = try #require(
            LaunchArgumentParser.parse(
                from: ["app", "-bufferSize", "42", "-flushInterval", "2.5"]
            )
        )
        #expect(configuration.logBuffering == .bounded(maxCount: 42, flushEvery: 2.5))
    }

    @Test("-disableX 플래그가 비활성 목적지를 모은다")
    func parsesDisableFlags() throws {
        let configuration = try #require(
            LaunchArgumentParser.parse(from: ["app", "-disableConsole", "-disableFile"])
        )
        #expect(configuration.disabledDestinationIDs == ["console", "file"])
    }

    @Test("-enableX는 비활성 목록에서 제거한다")
    func enableFlagRemovesFromDisabled() throws {
        let base = TraceRuntimeConfiguration(disabledDestinationIDs: ["console"])
        let configuration = try #require(
            LaunchArgumentParser.parse(from: ["app", "-enableConsole"], base: base)
        )
        #expect(configuration.disabledDestinationIDs.isEmpty)
    }

    @Test("-disableDestination은 임의 벤더 어댑터도 끌 수 있다")
    func parsesArbitraryDestinationIdentifier() throws {
        let configuration = try #require(
            LaunchArgumentParser.parse(
                from: ["app", "-disableDestination", "firebase.crashlytics"]
            )
        )
        #expect(configuration.disabledDestinationIDs == ["firebase.crashlytics"])
    }

    @Test("base 설정의 값은 인자에 없으면 유지된다")
    func keepsBaseValuesWhenArgumentMissing() throws {
        let base = TraceRuntimeConfiguration(
            minimumLevel: .info,
            enabledCategories: ["Network"]
        )
        let configuration = try #require(
            LaunchArgumentParser.parse(from: ["app", "-disableFile"], base: base)
        )

        #expect(configuration.minimumLevel == .info)
        #expect(configuration.enabledCategories == ["Network"])
    }

    @Test("마스킹 스위치는 런타임 설정이 아니라 빌더 조회로 노출된다 (R-5)")
    func maskingSwitchIsBuildTimeOnly() {
        #expect(LaunchArgumentParser.isMaskingDisabled(in: ["app", "-disableMasking"]))
        #expect(!LaunchArgumentParser.isMaskingDisabled(in: ["app", "-enableMasking"]))
        #expect(!LaunchArgumentParser.isMaskingDisabled(in: ["app"]))
    }

    @Test("내장 목적지 활성 여부 조회")
    func reportsDestinationEnablement() {
        #expect(
            LaunchArgumentParser.isDestinationEnabled(.console, in: ["app", "-disableConsole"]) == false
        )
        #expect(
            LaunchArgumentParser.isDestinationEnabled(.oslog, in: ["app", "-enableOSLog"]) == true
        )
        #expect(LaunchArgumentParser.isDestinationEnabled(.file, in: ["app"]) == nil)
    }
}
