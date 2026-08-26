// UIKitDemoModel.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-26.

import Foundation
import TraceKit

enum UIKitDemoScreen: Sendable {
    case root
    case detail

    var name: String {
        switch self {
        case .root: "UIKitDemo"
        case .detail: "UIKitDemoDetail"
        }
    }

    var screenClass: String {
        switch self {
        case .root: "UIKitDemoViewController"
        case .detail: "UIKitDemoDetailViewController"
        }
    }
}

enum UIKitDemoInputResult: Equatable, Sendable {
    case accepted
    case empty
}

enum UIKitDemoAlertAction: String, Sendable {
    case confirm
    case cancel
}

enum UIKitDemoError: LocalizedError, Sendable {
    case generated
    case simulatedCrash

    var errorDescription: String? {
        switch self {
        case .generated:
            "UIKit 데모에서 생성한 typed error"
        case .simulatedCrash:
            "UIKit 데모의 안전한 crash simulation"
        }
    }
}

@MainActor
protocol UIKitDemoCrashHandling: AnyObject {
    func simulateCrash(contextID: TraceContextID?) async
    func triggerRealCrash(contextID: TraceContextID?) async
}

extension CrashDemoViewModel: UIKitDemoCrashHandling {}

@MainActor
final class UIKitDemoModel {
    private(set) var isCrashArmed = false

    var hasContextID: Bool {
        contextID != nil
    }

    private var contextID: TraceContextID?
    private let crashHandler: any UIKitDemoCrashHandling

    init(
        contextID: TraceContextID?,
        crashHandler: (any UIKitDemoCrashHandling)? = nil
    ) {
        self.contextID = contextID
        self.crashHandler = crashHandler ?? CrashDemoViewModel(checksPreviousCrash: false)
    }

    func update(contextID: TraceContextID?) {
        self.contextID = contextID
    }

    func recordScreen(_ screen: UIKitDemoScreen) async {
        guard let contextID else { return }
        await TraceKit.trackScreen(
            screen.name,
            contextID: contextID,
            screenClass: screen.screenClass,
            properties: ["implementation": .string("uikit")]
        )
    }

    func submitInput(_ input: String) async -> UIKitDemoInputResult {
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty else { return .empty }
        let contextID = contextID

        await recordInteraction(
            level: .info,
            message: "UIKit 사용자 입력 제출",
            event: "uikit_input_submitted",
            properties: [
                "character_count": .int(trimmedInput.count),
                "element_type": .string("text_field"),
            ],
            contextID: contextID
        )
        return .accepted
    }

    func recordDetailNavigation() async {
        let contextID = contextID
        await recordInteraction(
            level: .info,
            message: "UIKit 상세 화면 이동",
            event: "uikit_detail_tap",
            properties: [
                "destination": .string(UIKitDemoScreen.detail.name),
                "element_type": .string("button"),
            ],
            contextID: contextID
        )
    }

    func recordAlertPresented() async {
        let contextID = contextID
        await recordInteraction(
            level: .info,
            message: "UIKit alert 표시",
            event: "uikit_alert_presented",
            properties: ["alert_id": .string("demo_confirmation")],
            contextID: contextID
        )
    }

    func recordAlertAction(_ action: UIKitDemoAlertAction) async {
        let contextID = contextID
        await recordInteraction(
            level: .info,
            message: "UIKit alert 응답",
            event: "uikit_alert_action",
            properties: [
                "alert_id": .string("demo_confirmation"),
                "action": .string(action.rawValue),
            ],
            contextID: contextID
        )
    }

    func generateError() async {
        let contextID = contextID
        await recordInteraction(
            level: .warning,
            message: "UIKit typed error 생성 직전",
            event: "uikit_error_generated",
            properties: ["error_kind": .string("generated")],
            contextID: contextID
        )
        await TraceKit.record(
            UIKitDemoError.generated,
            severity: .error,
            category: "UIKitDemo",
            contextID: contextID,
            metadata: ["source": .string("error_button")]
        )
    }

    func simulateCrash() async {
        let contextID = contextID
        await recordInteraction(
            level: .warning,
            message: "UIKit 안전한 crash simulation",
            event: "uikit_crash_simulated",
            properties: ["terminates_app": .bool(false)],
            contextID: contextID
        )
        await TraceKit.record(
            UIKitDemoError.simulatedCrash,
            severity: .error,
            category: "UIKitDemo",
            contextID: contextID,
            metadata: ["terminates_app": .bool(false)]
        )
        await crashHandler.simulateCrash(contextID: contextID)
    }

    func setCrashArmed(_ isArmed: Bool) {
        isCrashArmed = isArmed
    }

    @discardableResult
    func requestRealCrash() async -> Bool {
        guard isCrashArmed else { return false }
        isCrashArmed = false
        let contextID = contextID

        await recordInteraction(
            level: .fatal,
            message: "UIKit 실제 crash 요청",
            event: "uikit_crash_requested",
            properties: ["terminates_app": .bool(true)],
            contextID: contextID
        )
        await TraceKit.flush()
        await crashHandler.triggerRealCrash(contextID: contextID)
        return true
    }

    func recordTimelineRequest() async {
        let contextID = contextID
        await recordInteraction(
            level: .info,
            message: "UIKit 데모에서 Timeline 열기",
            event: "uikit_timeline_tap",
            properties: ["element_type": .string("button")],
            contextID: contextID
        )
    }

    private func recordInteraction(
        level: TraceLevel,
        message: String,
        event: String,
        properties: [String: TraceMetadataValue],
        contextID: TraceContextID?
    ) async {
        await TraceKit.log(
            level: level,
            message,
            category: "UIKitDemo",
            contextID: contextID,
            metadata: properties
        )
        await TraceKit.track(
            event,
            contextID: contextID,
            properties: properties
        )
    }
}
