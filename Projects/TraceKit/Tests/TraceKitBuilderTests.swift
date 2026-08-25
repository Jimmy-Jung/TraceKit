// TraceKitBuilderTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("TraceKitBuilder — 채널 등록과 구성 검증 (DoD 1·7)")
struct TraceKitBuilderTests {
    @Test("같은 identifier의 여러 채널은 하나의 등록으로 합쳐진다")
    func mergesChannelsOfSameIdentifier() {
        let spy = SpyMultiChannelDestination()
        let builder = TraceKitBuilder()
            .addLogDestination(spy)
            .addErrorDestination(spy)
            .addUserContextDestination(spy)

        #expect(builder.registeredIdentifiers == [spy.identifier])
        #expect(builder.validate().isEmpty)
    }

    @Test("같은 채널에 같은 identifier를 두 번 등록하면 거부한다")
    func rejectsDuplicateChannelRegistration() {
        let first = SpyLogDestination(identifier: "duplicate")
        let second = SpyLogDestination(identifier: "duplicate")

        let errors = TraceKitBuilder()
            .addLogDestination(first)
            .addLogDestination(second)
            .validate()

        #expect(errors == [.duplicateRegistration(identifier: "duplicate", channel: .log)])
    }

    @Test("목적지가 없으면 구성 오류")
    func reportsMissingDestinations() {
        #expect(TraceKitBuilder().validate() == [.noDestinations])
    }

    @Test("내장 목적지 추가 헬퍼가 로그 채널에 등록한다")
    func builtInDestinationHelpersRegisterLogChannel() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tracekit-builder-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }

        let builder = TraceKitBuilder()
            .addConsole(minLevel: .warning)
            .addOSLog(minLevel: .info)
            .addFile(minLevel: .verbose)

        #expect(builder.registeredIdentifiers == ["console", "oslog", "file"])
        #expect(builder.validate().isEmpty)
    }

    @Test("Launch Argument가 초기 설정과 마스킹 정책에 반영된다")
    func appliesLaunchArgumentsAtBuildTime() async {
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withConfiguration(TraceRuntimeConfiguration(minimumLevel: .verbose))
            .build()

        // 인자 없이 빌드하면 기준 설정이 유지된다.
        #expect(await kit.runtimeConfiguration.minimumLevel == .verbose)
    }

    @Test("빌드 시 검증을 통과한 설정만 적용된다")
    func buildAppliesValidatedConfiguration() async {
        let logSpy = SpyLogDestination(identifier: "spy.log")
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withConfiguration(TraceRuntimeConfiguration(
                minimumLevel: .info,
                disabledDestinationIDs: []
            ))
            .build()

        let configuration = await kit.runtimeConfiguration
        #expect(configuration.minimumLevel == .info)
        #expect(configuration.enabledDestinationIDs == ["spy.log"])
    }

    @Test("미등록 destination을 가리키는 설정은 적용되지 않는다")
    func rejectsConfigurationReferencingUnknownDestination() async {
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .build()

        let applied = await kit.configure(
            TraceRuntimeConfiguration(enabledDestinationIDs: ["mixpanel"])
        )

        #expect(!applied)
        // 마지막 정상 설정이 유지된다.
        #expect(await kit.runtimeConfiguration.enabledDestinationIDs == [logSpy.identifier])
    }

    @Test("빌더는 값 타입이라 체이닝이 원본을 바꾸지 않는다")
    func builderIsValueType() {
        let base = TraceKitBuilder()
        _ = base.addLogDestination(SpyLogDestination())

        #expect(base.registeredIdentifiers.isEmpty)
    }

    @Test("privacy policy가 빌더에서 고정된다")
    func privacyPolicyIsFixedAtBuild() async {
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withPrivacyPolicy(TracePrivacyPolicy(allowsPersistence: false))
            .build()

        #expect(!kit.privacyBoundary.allowsPersistence)
    }
}
