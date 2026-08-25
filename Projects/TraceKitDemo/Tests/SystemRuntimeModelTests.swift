// SystemRuntimeModelTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Testing
import TraceKit
@testable import TraceKitDemo

@Suite("System Runtime 설정")
@MainActor
struct SystemRuntimeModelTests {
    @Test("즉시 전달 설정을 TraceRuntimeConfiguration으로 만든다")
    func makesImmediateConfiguration() {
        let model = SystemRuntimeModel()
        model.minimumLevel = .warning
        model.sampleRate = 0.4
        model.bufferingMode = .immediate

        let configuration = model.configuration

        #expect(configuration.minimumLevel == .warning)
        #expect(configuration.defaultPolicy?.sampleRate == 0.4)
        #expect(configuration.logBuffering == .immediate)
    }

    @Test("bounded 설정에 개수와 주기를 보존한다")
    func makesBoundedConfiguration() {
        let model = SystemRuntimeModel()
        model.bufferingMode = .bounded
        model.bufferCount = 120
        model.flushInterval = 8

        #expect(
            model.configuration.logBuffering
                == .bounded(maxCount: 120, flushEvery: 8)
        )
    }

    @Test("TraceKit이 설정을 수락하면 적용 상태와 스냅샷을 갱신한다")
    func marksAcceptedConfigurationAsApplied() async {
        var received: TraceRuntimeConfiguration?
        let model = SystemRuntimeModel { configuration in
            received = configuration
            return true
        }
        model.minimumLevel = .error

        await model.apply()

        #expect(model.applyState == .applied)
        #expect(model.lastAppliedConfiguration == received)
        #expect(received?.minimumLevel == .error)
        #expect(!model.hasUnappliedChanges)
    }

    @Test("TraceKit이 설정을 거부하면 실패 상태를 표시한다")
    func marksRejectedConfigurationAsFailed() async {
        let model = SystemRuntimeModel(configure: { _ in false })

        await model.apply()

        #expect(model.applyState == .rejected)
        #expect(model.lastAppliedConfiguration == nil)
    }

    @Test("거부된 변경은 마지막 성공 설정을 지우지 않는다")
    func rejectedChangeKeepsLastAppliedConfiguration() async {
        var shouldAccept = true
        let model = SystemRuntimeModel { _ in shouldAccept }
        await model.apply()
        let accepted = model.lastAppliedConfiguration

        shouldAccept = false
        model.minimumLevel = .fatal
        await model.apply()

        #expect(model.applyState == .rejected)
        #expect(model.lastAppliedConfiguration == accepted)
    }

    @Test("적용 후 draft를 수정하면 미적용 변경으로 판정한다")
    func detectsUnappliedChanges() async {
        let model = SystemRuntimeModel(configure: { _ in true })
        await model.apply()

        model.sampleRate = 0.5

        #expect(model.hasUnappliedChanges)
        #expect(model.applyState == .dirty)
    }

    @Test("Flush 실행 완료 상태를 표시한다")
    func completesFlush() async {
        var callCount = 0
        let model = SystemRuntimeModel(flush: { callCount += 1 })

        await model.flush()

        #expect(callCount == 1)
        #expect(model.flushState == .completed)
    }
}
