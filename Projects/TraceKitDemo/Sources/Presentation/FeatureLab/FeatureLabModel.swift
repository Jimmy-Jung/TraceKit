// FeatureLabModel.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Observation
import TraceKit

enum FeatureLabActionID: String, CaseIterable, Hashable, Sendable {
    case logVerbose
    case logDebug
    case logInfo
    case logWarning
    case logError
    case logFatal
    case analyticsEvent
    case screenView
    case userLogin
    case userLogout
    case typedError
    case measureSuccess
    case measureFailure
    case measureCancellation
    case manualSpan
    case diagnostic
    case privacyPayload
}

enum FeatureLabGroup: String, CaseIterable, Identifiable, Sendable {
    case logs
    case analyticsAndContext
    case error
    case performance
    case diagnosticAndPrivacy

    var id: Self { self }

    var title: String {
        switch self {
        case .logs: "로그"
        case .analyticsAndContext: "분석 및 컨텍스트"
        case .error: "에러"
        case .performance: "성능"
        case .diagnosticAndPrivacy: "진단 및 개인정보"
        }
    }

    var description: String {
        switch self {
        case .logs: "각 로그 레벨이 pipeline을 통과하는지 확인합니다."
        case .analyticsAndContext: "이벤트, 화면, 사용자 컨텍스트를 독립된 채널로 기록합니다."
        case .error: "문자열이 아닌 원본 Error 타입을 기록합니다."
        case .performance: "성공, 실패, 취소와 수동 span lifecycle을 비교합니다."
        case .diagnosticAndPrivacy: "진단 fixture와 개인정보 마스킹 결과를 확인합니다."
        }
    }
}

struct FeatureLabAction: Identifiable, Equatable, Sendable {
    let id: FeatureLabActionID
    let group: FeatureLabGroup
    let title: String
    let description: String
    let systemImage: String
    let channel: TraceChannel
    let logLevel: TraceLevel?

    static let all: [FeatureLabAction] = [
        log(.verbose, id: .logVerbose, title: "Verbose"),
        log(.debug, id: .logDebug, title: "Debug"),
        log(.info, id: .logInfo, title: "Info"),
        log(.warning, id: .logWarning, title: "Warning"),
        log(.error, id: .logError, title: "Error"),
        log(.fatal, id: .logFatal, title: "Fatal"),
        FeatureLabAction(
            id: .analyticsEvent,
            group: .analyticsAndContext,
            title: "Analytics Event",
            description: "feature_lab_action_tap 이벤트를 기록합니다.",
            systemImage: "chart.bar.xaxis",
            channel: .analytics,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .screenView,
            group: .analyticsAndContext,
            title: "Screen View",
            description: "현재 contextID로 FeatureLab 화면을 다시 기록합니다.",
            systemImage: "rectangle.on.rectangle",
            channel: .analytics,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .userLogin,
            group: .analyticsAndContext,
            title: "Login Context",
            description: "demo-user와 plan 속성을 설정합니다.",
            systemImage: "person.crop.circle.badge.checkmark",
            channel: .userContext,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .userLogout,
            group: .analyticsAndContext,
            title: "Logout Context",
            description: "nil user context를 전달해 로그아웃을 기록합니다.",
            systemImage: "person.crop.circle.badge.xmark",
            channel: .userContext,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .typedError,
            group: .error,
            title: "Typed Error",
            description: "FeatureLabDemoError 타입을 그대로 기록합니다.",
            systemImage: "exclamationmark.triangle",
            channel: .error,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .measureSuccess,
            group: .performance,
            title: "Measure Success",
            description: "작업을 success 상태로 종료합니다.",
            systemImage: "stopwatch",
            channel: .performance,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .measureFailure,
            group: .performance,
            title: "Measure Failure",
            description: "throw 경로를 failure 상태로 종료합니다.",
            systemImage: "stopwatch.fill",
            channel: .performance,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .measureCancellation,
            group: .performance,
            title: "Measure Cancelled",
            description: "CancellationError 경로를 cancelled 상태로 종료합니다.",
            systemImage: "xmark.circle",
            channel: .performance,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .manualSpan,
            group: .performance,
            title: "Manual Span",
            description: "startSpan과 endSpan lifecycle을 직접 실행합니다.",
            systemImage: "point.topleft.down.to.point.bottomright.curvepath",
            channel: .performance,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .diagnostic,
            group: .diagnosticAndPrivacy,
            title: "Diagnostic Fixture",
            description: "테스트용 hang 진단 payload를 기록합니다.",
            systemImage: "waveform.path.ecg",
            channel: .diagnostic,
            logLevel: nil
        ),
        FeatureLabAction(
            id: .privacyPayload,
            group: .diagnosticAndPrivacy,
            title: "Privacy Payload",
            description: "이메일과 카드 번호를 실제 pipeline에 보내 마스킹을 확인합니다.",
            systemImage: "hand.raised",
            channel: .log,
            logLevel: nil
        ),
    ]

    static func actions(in group: FeatureLabGroup) -> [FeatureLabAction] {
        all.filter { $0.group == group }
    }

    private static func log(
        _ level: TraceLevel,
        id: FeatureLabActionID,
        title: String
    ) -> FeatureLabAction {
        FeatureLabAction(
            id: id,
            group: .logs,
            title: title,
            description: "\(level.name) 레벨 메시지를 기록합니다.",
            systemImage: "text.alignleft",
            channel: .log,
            logLevel: level
        )
    }
}

enum FeatureLabRequestStatus: Equatable, Sendable {
    case requested

    var title: String { "실행 요청됨" }

    static let timelineHint = "Timeline에서 확인"
}

@MainActor
@Observable
final class FeatureLabModel {
    private(set) var requestedActionIDs: Set<FeatureLabActionID> = []
    private(set) var lastRequestedActionID: FeatureLabActionID?

    func status(for actionID: FeatureLabActionID) -> FeatureLabRequestStatus? {
        requestedActionIDs.contains(actionID) ? .requested : nil
    }

    func markRequested(_ actionID: FeatureLabActionID) {
        requestedActionIDs = requestedActionIDs.union([actionID])
        lastRequestedActionID = actionID
    }

    func run(_ action: FeatureLabAction, contextID: TraceContextID?) async {
        markRequested(action.id)

        switch action.id {
        case .logVerbose, .logDebug, .logInfo, .logWarning, .logError, .logFatal:
            guard let level = action.logLevel else { return }
            await TraceKit.log(
                level: level,
                "Feature Lab \(level.name) 로그",
                category: "FeatureLab",
                contextID: contextID,
                metadata: ["action_id": .string(action.id.rawValue)]
            )

        case .analyticsEvent:
            await TraceKit.track(
                "feature_lab_action_tap",
                contextID: contextID,
                properties: [
                    "element_id": .string("analytics_event"),
                    "element_type": .string("button"),
                ]
            )

        case .screenView:
            await TraceKit.trackScreen(
                "FeatureLab",
                contextID: contextID,
                screenClass: "FeatureLabView",
                properties: ["source": .string("manual_action")]
            )

        case .userLogin:
            await TraceKit.setUser(
                id: "demo-user",
                attributes: ["plan": .string("demo")]
            )

        case .userLogout:
            await TraceKit.setUser(id: nil)

        case .typedError:
            await TraceKit.record(
                FeatureLabDemoError.paymentDeclined,
                severity: .error,
                category: "FeatureLab",
                contextID: contextID,
                metadata: ["flow": .string("checkout")]
            )

        case .measureSuccess:
            let _: Void = await TraceKit.measure(
                name: "feature_lab_measure_success",
                category: "FeatureLab",
                contextID: contextID
            ) {
                await Task.yield()
            }

        case .measureFailure:
            do {
                let _: Void = try await TraceKit.measure(
                    name: "feature_lab_measure_failure",
                    category: "FeatureLab",
                    contextID: contextID
                ) {
                    throw FeatureLabDemoError.measureFailed
                }
            } catch FeatureLabDemoError.measureFailed {
                // 실패 span을 만드는 데모의 예상 경로입니다.
            } catch {
                await TraceKit.record(error, category: "FeatureLab", contextID: contextID)
            }

        case .measureCancellation:
            do {
                let _: Void = try await TraceKit.measure(
                    name: "feature_lab_measure_cancelled",
                    category: "FeatureLab",
                    contextID: contextID
                ) {
                    throw CancellationError()
                }
            } catch is CancellationError {
                // cancelled span을 만드는 데모의 예상 경로입니다.
            } catch {
                await TraceKit.record(error, category: "FeatureLab", contextID: contextID)
            }

        case .manualSpan:
            let span = await TraceKit.startSpan(
                name: "feature_lab_manual_span",
                category: "FeatureLab",
                contextID: contextID,
                metadata: ["source": .string("feature_lab")]
            )
            await Task.yield()
            await TraceKit.endSpan(
                span,
                status: .success,
                extra: ["step_count": .int(1)]
            )

        case .diagnostic:
            await TraceKit.record(TraceDiagnostic(
                id: "feature-lab-\(UUID().uuidString)",
                kind: .hang,
                occurredAt: Date(),
                metadata: ["fixture": .bool(true)]
            ))

        case .privacyPayload:
            await TraceKit.info(
                "Privacy fixture email=demo.user@example.com card=4111-1111-1111-1111",
                category: "FeatureLab",
                contextID: contextID,
                metadata: [
                    "email": .string("demo.user@example.com"),
                    "card": .string("4111-1111-1111-1111"),
                ]
            )
        }
    }
}

enum FeatureLabDemoError: LocalizedError, Sendable {
    case paymentDeclined
    case measureFailed

    var errorDescription: String? {
        switch self {
        case .paymentDeclined: "데모 결제가 거절되었습니다."
        case .measureFailed: "데모 측정 작업이 실패했습니다."
        }
    }
}
