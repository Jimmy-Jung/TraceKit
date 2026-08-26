// UIKitDemoTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-26.

import Testing
import TraceKit
@testable import TraceKitDemo
import UIKit

@Suite("UIKit demo", .serialized)
@MainActor
struct UIKitDemoTests {
    @Test("입력 원문 없이 길이만 log와 product event에 기록한다")
    func inputSubmissionIsSanitized() async {
        let (model, stream, _) = await makeSubject()
        let privateInput = "secret@example.com"

        let result = await model.submitInput(privateInput)
        await TraceKit.flush()

        #expect(result == .accepted)
        let records = await stream.records
        #expect(records.map(\.kind) == [.log, .event])
        #expect(records.first?.metadata["character_count"] == .int(privateInput.count))
        #expect(records.last?.title == "uikit_input_submitted")
        #expect(records.allSatisfy { item in
            !item.title.contains(privateInput)
                && !item.metadata.values.contains(.string(privateInput))
        })
    }

    @Test("빈 입력은 외부 signal 없이 거부한다")
    func emptyInputIsRejected() async {
        let (model, stream, _) = await makeSubject()

        let result = await model.submitInput("   ")
        await TraceKit.flush()

        #expect(result == .empty)
        #expect(await stream.records.isEmpty)
    }

    @Test("UIKit 화면 이동은 Previous Screen과 product event를 남긴다")
    func navigationBuildsScreenJourney() async {
        let (model, stream, _) = await makeSubject()

        await model.recordScreen(.root)
        await model.recordDetailNavigation()
        await model.recordScreen(.detail)
        await TraceKit.flush()

        let records = await stream.records
        let screens = records.compactMap { item -> TraceScreenView? in
            guard case let .screenView(screen) = item.signal else { return nil }
            return screen
        }
        let eventNames = records.compactMap { item -> String? in
            guard case let .event(event) = item.signal else { return nil }
            return event.name
        }

        #expect(screens.map(\.name) == ["UIKitDemo", "UIKitDemoDetail"])
        #expect(screens.map(\.screenClass) == [
            "UIKitDemoViewController",
            "UIKitDemoDetailViewController",
        ])
        #expect(screens.map(\.previousScreen) == [nil, "UIKitDemo"])
        #expect(eventNames == ["uikit_detail_tap"])
    }

    @Test("context가 늦게 준비되면 현재 UIKit 화면을 누락 없이 기록한다")
    func lateContextRecordsCurrentScreen() async {
        let (model, stream, _) = await makeSubject(contextID: nil)

        await model.recordScreen(.detail)
        model.update(contextID: TraceContextID("late-uikit-context"))
        await model.recordScreen(.detail)
        await TraceKit.flush()

        let screens = stream.records.compactMap { item -> TraceScreenView? in
            guard case let .screenView(screen) = item.signal else { return nil }
            return screen
        }
        #expect(screens.map(\.name) == ["UIKitDemoDetail"])
        #expect(screens.first?.contextID == TraceContextID("late-uikit-context"))
    }

    @Test("Alert와 typed error는 breadcrumb, product event, error 순서로 기록한다")
    func alertAndErrorSignalsHaveStableOrder() async {
        let (model, stream, _) = await makeSubject()

        await model.recordAlertPresented()
        await model.recordAlertAction(.confirm)
        await model.generateError()
        await TraceKit.flush()

        let records = await stream.records
        #expect(records.map(\.kind) == [
            .log, .event,
            .log, .event,
            .log, .event, .error,
        ])
        #expect(eventNames(in: records) == [
            "uikit_alert_presented",
            "uikit_alert_action",
            "uikit_error_generated",
        ])

        let typedError = records.compactMap { item -> TraceError? in
            guard case let .error(error) = item.signal else { return nil }
            return error
        }.first
        #expect(typedError?.errorTypeName.contains("UIKitDemoError") == true)
    }

    @Test("안전한 crash simulation은 종료 없이 non-fatal error와 event를 남긴다")
    func safeCrashSimulationIsObservable() async {
        let (model, stream, crashHandler) = await makeSubject()

        await model.simulateCrash()
        await TraceKit.flush()

        let records = await stream.records
        #expect(crashHandler.simulationCount == 1)
        #expect(crashHandler.realCrashCount == 0)
        #expect(records.map(\.kind) == [.log, .event, .error])
        #expect(eventNames(in: records) == ["uikit_crash_simulated"])
    }

    @Test("실제 crash는 arm과 최종 확인이 모두 있어야 실행한다")
    func realCrashRequiresArming() async {
        let (model, stream, crashHandler) = await makeSubject()

        #expect(await model.requestRealCrash() == false)
        model.setCrashArmed(true)
        model.setCrashArmed(false)
        #expect(await model.requestRealCrash() == false)
        model.setCrashArmed(true)
        #expect(await model.requestRealCrash() == true)
        await TraceKit.flush()

        #expect(model.isCrashArmed == false)
        #expect(crashHandler.realCrashCount == 1)
        let records = await stream.records
        #expect(eventNames(in: records).count(where: { $0 == "uikit_crash_requested" }) == 1)
    }

    @Test("UIKit 화면은 모든 데모 control과 Timeline 진입점을 노출한다")
    func viewControllerExposesDemoControls() async {
        let (model, stream, _) = await makeSubject()
        var timelineRequestCount = 0
        let controller = UIKitDemoViewController(model: model) {
            timelineRequestCount += 1
        }

        controller.loadViewIfNeeded()

        let identifiers = Set(controller.view.allSubviews.compactMap(\.accessibilityIdentifier))
        #expect(Set([
            "uikit-demo-input",
            "uikit-demo-submit",
            "uikit-demo-navigation",
            "uikit-demo-alert",
            "uikit-demo-error",
            "uikit-demo-crash-simulation",
            "uikit-demo-crash-arm",
            "uikit-demo-real-crash",
        ]).isSubset(of: identifiers))
        #expect(controller.navigationItem.rightBarButtonItem?.accessibilityIdentifier == "uikit-demo-timeline")
        #expect(controller.realCrashButton.isEnabled == false)

        let crashArmSwitch = controller.view.allSubviews
            .first { $0.accessibilityIdentifier == "uikit-demo-crash-arm" } as? UISwitch
        #expect(crashArmSwitch?.accessibilityLabel == "실제 crash 잠금 해제")

        await controller.requestTimeline()
        await TraceKit.flush()

        #expect(timelineRequestCount == 1)
        #expect(await eventNames(in: stream.records) == ["uikit_timeline_tap"])
    }

    @Test("MainTabView에 UIKit 탭 메타데이터가 포함된다")
    func mainTabContainsUIKitDemo() {
        #expect(MainTabView.Tab.uikitDemo.title == "UIKit")
        #expect(MainTabView.Tab.uikitDemo.icon == "rectangle.3.group.bubble")
    }

    private func makeSubject(
        contextID: TraceContextID? = TraceContextID("uikit-demo-test")
    ) async -> (
        UIKitDemoModel,
        TraceStream,
        UIKitDemoCrashHandlerSpy
    ) {
        await TraceKitSetup.configure()

        let stream = TraceStream(maxRecords: 100)
        let destination = InMemoryTraceDestination(stream: stream)
        _ = await TraceKitBuilder()
            .withPrivacyPolicy(.default)
            .withConfiguration(.debug)
            .addLogDestination(destination)
            .addErrorDestination(destination)
            .addAnalyticsDestination(destination)
            .buildAsShared()

        let crashHandler = UIKitDemoCrashHandlerSpy()
        let model = UIKitDemoModel(
            contextID: contextID,
            crashHandler: crashHandler
        )
        return (model, stream, crashHandler)
    }

    private func eventNames(in records: [TraceTimelineItem]) -> [String] {
        records.compactMap { item -> String? in
            guard case let .event(event) = item.signal else { return nil }
            return event.name
        }
    }
}

@MainActor
private final class UIKitDemoCrashHandlerSpy: UIKitDemoCrashHandling {
    private(set) var simulationCount = 0
    private(set) var realCrashCount = 0

    func simulateCrash(contextID _: TraceContextID?) async {
        simulationCount += 1
    }

    func triggerRealCrash(contextID _: TraceContextID?) async {
        realCrashCount += 1
    }
}

private extension UIView {
    var allSubviews: [UIView] {
        subviews + subviews.flatMap(\.allSubviews)
    }
}
