// RuntimeComponentTests.swift
// TraceKitTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKit

@Suite("런타임 구성 요소 — 컨텍스트 제공자·내장 목적지")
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
        await provider.setAttribute(key: "plan", value: .string("premium"))

        let updatedContext = await provider.currentContext()
        #expect(updatedContext.userId == "user-1")
        #expect(updatedContext.sessionId == "session-1")
        #expect(updatedContext.customAttributes["plan"] == .string("premium"))

        await provider.removeAttribute(key: "plan")
        let newSessionID = await provider.startNewSession()
        #expect(await provider.currentContext().sessionId == newSessionID)

        await provider.reset()
        let resetContext = await provider.currentContext()
        #expect(resetContext.userId == nil)
        #expect(resetContext.sessionId == nil)
        #expect(resetContext.customAttributes.isEmpty)
    }

    @Test("Console Destination의 출력 경로")
    func consoleDestinationOutputPaths() async {
        let info = makeTestMessage(level: .info, message: "info")
        let error = makeTestMessage(level: .error, message: "error")

        let standardOutput = ConsoleTraceDestination(
            identifier: "console.stdout",
            formatter: PrettyTraceFormatter.minimal,
            outputStream: .stdout
        )
        let standardError = ConsoleTraceDestination(
            identifier: "console.stderr",
            formatter: PrettyTraceFormatter.minimal,
            outputStream: .stderr
        )
        let automaticOutput = ConsoleTraceDestination(
            formatter: PrettyTraceFormatter.minimal,
            outputStream: .auto
        )

        await standardOutput.log(info)
        await standardError.log(error)
        await automaticOutput.log(info)
        await automaticOutput.log(error)
        await automaticOutput.flush()

        #expect(automaticOutput.identifier == "console")
    }

    @Test("OSLog Destination의 전체 레벨 변환")
    func osLogDestinationMapsAllLevels() async {
        let destination = OSTraceDestination(
            subsystem: "com.tracekit.tests",
            category: "RuntimeComponentTests",
            formatter: PrettyTraceFormatter.minimal
        )

        for level in TraceLevel.allCases {
            await destination.log(makeTestMessage(level: level, message: level.name))
        }
        await destination.flush()

        #expect(destination.identifier == "oslog")
    }

    @Test("File Destination은 임계치와 flush에서 디스크에 기록한다")
    func fileDestinationWritesAtThresholdAndFlush() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tracekit-file-destination-\(UUID().uuidString)")
        let fileManager = TraceFileManager(baseDirectory: directory)
        let destination = FileTraceDestination(fileManager: fileManager, writeThreshold: 2)

        await destination.log(makeTestMessage(message: "first"))
        #expect(await destination.pendingLineCount == 1)

        await destination.log(makeTestMessage(message: "second"))
        #expect(await destination.pendingLineCount == 0)

        await destination.log(makeTestMessage(message: "third"))
        await destination.flush()
        #expect(await destination.pendingLineCount == 0)

        try? FileManager.default.removeItem(at: directory)
    }

    @Test("Builder가 기본 컨텍스트 제공자를 연결한다")
    func builderWiresDefaultContextProvider() async throws {
        let logSpy = SpyLogDestination()
        let kit = await TraceKitBuilder()
            .addLogDestination(logSpy)
            .withDefaultContextProvider(environment: .production)
            .build()

        await kit.info("builder runtime")
        await kit.flush()

        let message = try #require(await logSpy.messages.first)
        #expect(message.message == "builder runtime")
        #expect(message.userContext?.environment == .production)
    }
}
