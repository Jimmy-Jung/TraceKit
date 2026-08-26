// FeatureLabModelTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Testing
import TraceKit
@testable import TraceKitDemo

@Suite("Feature Lab model", .serialized)
@MainActor
struct FeatureLabModelTests {
    @Test("카탈로그는 모든 action을 중복 없이 제공한다")
    func catalogContainsEveryActionOnce() {
        let actionIDs = FeatureLabAction.all.map(\.id)

        #expect(Set(actionIDs) == Set(FeatureLabActionID.allCases))
        #expect(actionIDs.count == Set(actionIDs).count)
    }

    @Test("로그 action은 여섯 개 TraceLevel을 순서대로 포함한다")
    func logActionsCoverEveryTraceLevel() {
        let levels = FeatureLabAction.all.compactMap(\.logLevel)

        #expect(levels == TraceLevel.allCases)
    }

    @Test("카탈로그는 TraceKit의 모든 semantic channel을 포함한다")
    func catalogCoversEverySemanticChannel() {
        let channels = Set(FeatureLabAction.all.map(\.channel.rawValue))
        let expectedChannels = Set(TraceChannel.allCases.map(\.rawValue))

        #expect(channels == expectedChannels)
    }

    @Test("요청 상태는 실행 성공을 주장하지 않는다")
    func requestStateOnlyReportsRequestAndTimelineHint() {
        let model = FeatureLabModel()

        #expect(model.status(for: .analyticsEvent) == nil)

        model.markRequested(.analyticsEvent)

        #expect(model.lastRequestedActionID == .analyticsEvent)
        #expect(model.status(for: .analyticsEvent) == .requested)
        #expect(FeatureLabRequestStatus.requested.title == "실행 요청됨")
        #expect(FeatureLabRequestStatus.timelineHint == "Timeline에서 확인")
    }

    @Test("모든 action이 실제 semantic channel과 privacy boundary를 통과한다")
    func actionsDispatchTraceSignals() async {
        await TraceKitSetup.configure()

        let stream = TraceStream(maxRecords: 100)
        let destination = InMemoryTraceDestination(stream: stream)
        _ = await TraceKitBuilder()
            .withPrivacyPolicy(.default)
            .withConfiguration(.debug)
            .addLogDestination(destination)
            .addErrorDestination(destination)
            .addAnalyticsDestination(destination)
            .addPerformanceDestination(destination)
            .addUserContextDestination(destination)
            .addDiagnosticDestination(destination)
            .buildAsShared()

        let model = FeatureLabModel()
        let contextID = TraceContextID("feature-lab-test")
        for action in FeatureLabAction.all {
            let firstNewRecord = stream.records.count
            await model.run(action, contextID: contextID)
            await TraceKit.flush()
            let actionRecords = stream.records.dropFirst(firstNewRecord).filter { item in
                item.contextID == contextID.rawValue || item.kind.hasNoContextID
            }
            assertExpectedSignals(for: action, in: actionRecords)
        }

        let scenarioModel = IntegrationScenariosModel()
        let terminalSteps: [IntegrationScenario: IntegrationScenarioStep] = [
            .success: .completed,
            .paymentFailure: .failed,
            .cancellation: .cancelled,
        ]
        for scenario in IntegrationScenario.allCases {
            let firstNewRecord = stream.records.count
            await scenarioModel.run(scenario, contextID: contextID)
            await TraceKit.flush()
            #expect(scenarioModel.step == terminalSteps[scenario])
            let scenarioRecords = stream.records.dropFirst(firstNewRecord).filter {
                $0.contextID == contextID.rawValue || $0.kind == .spanEnded
            }
            assertExpectedSignals(for: scenario, in: scenarioRecords)
            scenarioModel.reset()
        }
        await TraceKit.flush()

        #expect(Set(stream.records.map(\.kind)) == Set(TraceTimelineItem.Kind.allCases))
        #expect(model.requestedActionIDs == Set(FeatureLabActionID.allCases))

        let typedError = stream.records.compactMap { item -> TraceError? in
            guard case let .error(error) = item.signal else { return nil }
            return error
        }.first
        #expect(typedError?.errorTypeName == String(reflecting: FeatureLabDemoError.self))
        #expect(typedError?.errorTypeName.contains("unknown context") == false)

        let spanStatuses = stream.records.compactMap { item -> TraceSpanStatus? in
            guard case let .spanEnded(span) = item.signal else { return nil }
            return span.status
        }
        #expect(spanStatuses.contains(.success))
        #expect(spanStatuses.contains(.failure))
        #expect(spanStatuses.contains(.cancelled))

        let privacyLog = stream.records.first { item in
            guard case let .log(message) = item.signal else { return false }
            return message.message.hasPrefix("Privacy fixture")
        }
        #expect(privacyLog?.title.contains("demo.user@example.com") == false)
        #expect(privacyLog?.title.contains("4111-1111-1111-1111") == false)
        #expect(privacyLog?.metadata["email"] != .string("demo.user@example.com"))
        #expect(privacyLog?.metadata["card"] != .string("4111-1111-1111-1111"))

        let eventNames = stream.records.compactMap { item -> String? in
            guard case let .event(event) = item.signal else { return nil }
            return event.name
        }
        #expect(eventNames.contains("checkout_completed"))
        #expect(eventNames.contains("checkout_failed"))
        #expect(eventNames.contains("checkout_cancelled"))
    }

    private func assertExpectedSignals(
        for action: FeatureLabAction,
        in records: [TraceTimelineItem]
    ) {
        switch action.id {
        case .logVerbose, .logDebug, .logInfo, .logWarning, .logError, .logFatal:
            #expect(records.count == 1)
            #expect(records.first?.kind == .log)
            #expect(records.first?.level == action.logLevel)
        case .analyticsEvent:
            #expect(records.map(\.kind) == [.event])
            #expect(records.first?.title == "feature_lab_action_tap")
        case .screenView:
            #expect(records.map(\.kind) == [.screen, .log])
            #expect(records.first?.title == "FeatureLab")
        case .userLogin, .userLogout:
            #expect(records.map(\.kind) == [.userContext])
        case .typedError:
            #expect(records.map(\.kind) == [.error])
        case .measureSuccess:
            #expect(spanStatuses(in: records) == [.success])
        case .measureFailure:
            #expect(spanStatuses(in: records) == [.failure])
        case .measureCancellation:
            #expect(spanStatuses(in: records) == [.cancelled])
        case .manualSpan:
            #expect(records.prefix(2).map(\.kind) == [.spanStarted, .spanEnded])
            #expect(spanStatuses(in: records) == [.success])
        case .diagnostic:
            #expect(records.map(\.kind) == [.diagnostic])
        case .privacyPayload:
            #expect(records.map(\.kind) == [.log])
            #expect(records.first?.title.contains("demo.user@example.com") == false)
            #expect(records.first?.metadata["email"] != .string("demo.user@example.com"))
        }
    }

    private func assertExpectedSignals(
        for scenario: IntegrationScenario,
        in records: [TraceTimelineItem]
    ) {
        let expectedStatus: TraceSpanStatus
        let expectedEvent: String
        switch scenario {
        case .success:
            expectedStatus = .success
            expectedEvent = "checkout_completed"
        case .paymentFailure:
            expectedStatus = .failure
            expectedEvent = "checkout_failed"
            #expect(records.contains { $0.kind == .error })
        case .cancellation:
            expectedStatus = .cancelled
            expectedEvent = "checkout_cancelled"
        }

        #expect(records.first?.kind == .spanStarted)
        #expect(spanStatuses(in: records) == [expectedStatus])
        #expect(records.contains { item in
            guard case let .event(event) = item.signal else { return false }
            return event.name == expectedEvent
        })

        let screens = records.compactMap { item -> TraceScreenView? in
            guard case let .screenView(screen) = item.signal else { return nil }
            return screen
        }
        let terminalScreen = switch scenario {
        case .success: "OrderComplete"
        case .paymentFailure: "PaymentError"
        case .cancellation: "CheckoutCancelled"
        }
        #expect(screens.map(\.name) == [
            "ProductList",
            "Cart",
            "Checkout",
            terminalScreen,
            "IntegrationScenarios",
        ])
        #expect(screens.allSatisfy { $0.screenClass == "IntegrationScenariosView" })
        #expect(screens.dropFirst().map(\.previousScreen) == [
            "ProductList",
            "Cart",
            "Checkout",
            terminalScreen,
        ])
    }

    private func spanStatuses(in records: [TraceTimelineItem]) -> [TraceSpanStatus] {
        records.compactMap { item in
            guard case let .spanEnded(span) = item.signal else { return nil }
            return span.status
        }
    }
}

private extension TraceTimelineItem.Kind {
    var hasNoContextID: Bool {
        switch self {
        case .spanEnded, .userContext, .diagnostic: true
        case .log, .error, .event, .screen, .spanStarted: false
        }
    }
}
