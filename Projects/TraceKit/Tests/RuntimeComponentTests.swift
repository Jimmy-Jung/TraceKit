// RuntimeComponentTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

struct RuntimeComponentTests {
    @Test("기본 사용자 컨텍스트 갱신과 초기화")
    func defaultUserContextProviderLifecycle() async {
        let provider = await DefaultUserContextProvider(environment: .release)
        let initialContext = await provider.currentContext()

        #expect(initialContext.environment == .release)
        #expect(!initialContext.deviceId.isEmpty)
        #expect(!initialContext.osVersion.isEmpty)
        #expect(!initialContext.deviceModel.isEmpty)

        await provider.setUserId("user-1")
        await provider.setSessionId("session-1")
        await provider.setAttribute(key: "plan", value: AnyCodable("premium"))

        let updatedContext = await provider.currentContext()
        #expect(updatedContext.userId == "user-1")
        #expect(updatedContext.sessionId == "session-1")
        #expect(updatedContext.customAttributes["plan"]?.value as? String == "premium")

        await provider.removeAttribute(key: "plan")
        let newSessionID = await provider.startNewSession()
        #expect((await provider.currentContext()).sessionId == newSessionID)

        await provider.reset()
        let resetContext = await provider.currentContext()
        #expect(resetContext.userId == nil)
        #expect(resetContext.sessionId == nil)
        #expect(resetContext.customAttributes.isEmpty)
    }

    @Test("Console Destination의 레벨 필터와 출력 경로")
    func consoleDestinationOutputPaths() async {
        let info = makeRuntimeMessage(level: .info, message: "info")
        let error = makeRuntimeMessage(level: .error, message: "error")

        let standardOutput = ConsoleTraceDestination(
            minLevel: .info,
            formatter: PrettyTraceFormatter.minimal,
            outputStream: .stdout
        )
        let standardError = ConsoleTraceDestination(
            minLevel: .error,
            formatter: PrettyTraceFormatter.minimal,
            outputStream: .stderr
        )
        let automaticOutput = ConsoleTraceDestination(
            minLevel: .info,
            formatter: PrettyTraceFormatter.minimal,
            outputStream: .auto
        )

        #expect(await standardOutput.shouldLog(info))
        #expect(!(await standardError.shouldLog(info)))

        await standardOutput.log(info)
        await standardError.log(error)
        await automaticOutput.log(info)
        await automaticOutput.log(error)
    }

    @Test("OSLog Destination의 전체 레벨 변환")
    func osLogDestinationMapsAllLevels() async {
        let destination = OSTraceDestination(
            subsystem: "com.tracekit.tests",
            category: "RuntimeComponentTests",
            formatter: PrettyTraceFormatter.minimal
        )

        for level in TraceLevel.allCases {
            await destination.log(
                makeRuntimeMessage(level: level, message: level.name)
            )
        }

        #expect(await destination.identifier == "oslog")
    }

    @Test("Builder가 샘플링과 기본 컨텍스트를 연결")
    @TraceKitActor
    func builderWiresSamplingAndDefaultContext() async throws {
        let destination = RuntimeTestDestination()
        let logger = await TraceKitBuilder()
            .addDestination(destination)
            .withSampling(policy: .debug)
            .withDefaultSanitizer()
            .withDefaultContextProvider(environment: .production)
            .build()

        await logger.info("builder runtime")

        let message = try #require(await destination.messages().first)
        #expect(message.message == "builder runtime")
        #expect(message.userContext?.environment == .production)
    }
}

private func makeRuntimeMessage(level: TraceLevel, message: String) -> TraceMessage {
    TraceMessage(
        level: level,
        message: message,
        category: "Test",
        file: #file,
        function: #function,
        line: #line
    )
}

private actor RuntimeTestDestination: TraceDestination {
    let identifier = "runtime-test"
    var minLevel: TraceLevel = .verbose
    var isEnabled = true
    private var storedMessages: [TraceMessage] = []

    func log(_ message: TraceMessage) async {
        guard shouldLog(message) else { return }
        storedMessages.append(message)
    }

    func messages() -> [TraceMessage] {
        storedMessages
    }
}
