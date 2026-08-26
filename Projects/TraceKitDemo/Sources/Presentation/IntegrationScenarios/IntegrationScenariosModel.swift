// IntegrationScenariosModel.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Observation
import TraceKit

enum IntegrationScenario: String, CaseIterable, Identifiable, Sendable {
    case success
    case paymentFailure
    case cancellation

    var id: Self { self }

    var title: String {
        switch self {
        case .success: "결제 성공"
        case .paymentFailure: "결제 실패"
        case .cancellation: "작업 취소"
        }
    }

    var subtitle: String {
        switch self {
        case .success: "로그 · 이벤트 · 성공 Span"
        case .paymentFailure: "로그 · Typed Error · 실패 Span"
        case .cancellation: "로그 · 취소 이벤트 · 취소 Span"
        }
    }

    var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .paymentFailure: "creditcard.trianglebadge.exclamationmark.fill"
        case .cancellation: "stop.circle.fill"
        }
    }

    var eventValue: String { rawValue }
}

enum IntegrationScenarioStep: Sendable, Equatable {
    case idle
    case browsing
    case cart
    case payment
    case completed
    case failed
    case cancelled

    var title: String {
        switch self {
        case .idle: "대기 중"
        case .browsing: "상품 탐색"
        case .cart: "장바구니 확인"
        case .payment: "결제 처리"
        case .completed: "시나리오 완료"
        case .failed: "실패 시나리오 종료"
        case .cancelled: "취소 시나리오 종료"
        }
    }

    var progress: Double {
        switch self {
        case .idle: 0
        case .browsing: 0.25
        case .cart: 0.5
        case .payment: 0.75
        case .completed, .failed, .cancelled: 1
        }
    }

    var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: true
        case .idle, .browsing, .cart, .payment: false
        }
    }

    var analyticsScreenName: String? {
        switch self {
        case .idle: nil
        case .browsing: "ProductList"
        case .cart: "Cart"
        case .payment: "Checkout"
        case .completed: "OrderComplete"
        case .failed: "PaymentError"
        case .cancelled: "CheckoutCancelled"
        }
    }
}

enum PaymentScenarioError: LocalizedError, Sendable {
    case cardLimitExceeded

    var errorDescription: String? {
        "카드 한도를 초과해 결제를 완료하지 못했습니다."
    }
}

@MainActor
@Observable
final class IntegrationScenariosModel {
    static let idleMessage = "시나리오를 선택해 TraceKit 동작을 확인하세요."

    private(set) var selectedScenario: IntegrationScenario?
    private(set) var step: IntegrationScenarioStep = .idle
    private(set) var statusMessage = idleMessage
    private(set) var isRunning = false

    var progress: Double { step.progress }

    func run(_ scenario: IntegrationScenario, contextID: TraceContextID?) async {
        guard !isRunning else { return }

        begin(scenario)
        let span = await TraceKit.startSpan(
            name: "demo_checkout_\(scenario.eventValue)",
            category: "Checkout",
            contextID: contextID,
            metadata: ["scenario": .string(scenario.eventValue)]
        )

        do {
            try await performCommonSteps(contextID: contextID)
            try Task.checkCancellation()

            switch scenario {
            case .success:
                await completeSuccess(span: span, contextID: contextID)
            case .paymentFailure:
                await completePaymentFailure(span: span, contextID: contextID)
            case .cancellation:
                throw CancellationError()
            }
        } catch is CancellationError {
            await completeCancellation(span: span, contextID: contextID)
        } catch {
            await trackScreen(for: .failed, contextID: contextID)
            await TraceKit.record(
                error,
                category: "Checkout",
                contextID: contextID,
                metadata: ["scenario": .string(scenario.eventValue)]
            )
            await TraceKit.endSpan(span, status: .failure)
            finish(as: .failed, message: "예상하지 못한 오류로 시나리오가 종료되었습니다.")
            await restoreScenarioScreen(contextID: contextID)
        }
    }

    func begin(_ scenario: IntegrationScenario) {
        selectedScenario = scenario
        step = .browsing
        statusMessage = "상품 탐색 단계를 진행하고 있습니다."
        isRunning = true
    }

    func advance(to step: IntegrationScenarioStep) {
        self.step = step
        statusMessage = "\(step.title) 단계를 진행하고 있습니다."
    }

    func finish(as step: IntegrationScenarioStep, message: String) {
        precondition(step.isTerminal, "시나리오는 종료 단계로만 완료할 수 있습니다.")
        self.step = step
        statusMessage = message
        isRunning = false
    }

    func reset() {
        selectedScenario = nil
        step = .idle
        statusMessage = Self.idleMessage
        isRunning = false
    }

    private func performCommonSteps(contextID: TraceContextID?) async throws {
        try await recordStep(
            .browsing,
            message: "데모 상품을 탐색했습니다.",
            category: "Shopping",
            contextID: contextID
        )
        try await recordStep(
            .cart,
            message: "데모 상품을 장바구니에 추가했습니다.",
            category: "Cart",
            contextID: contextID
        )
        try await recordStep(
            .payment,
            message: "데모 결제 처리를 시작했습니다.",
            category: "Checkout",
            contextID: contextID
        )
    }

    private func recordStep(
        _ step: IntegrationScenarioStep,
        message: String,
        category: String,
        contextID: TraceContextID?
    ) async throws {
        try Task.checkCancellation()
        advance(to: step)
        await trackScreen(for: step, contextID: contextID)
        TraceLog.info(message, category: category, contextID: contextID)
        try await Task.sleep(for: .milliseconds(650))
    }

    private func completeSuccess(
        span: TraceSpanStarted,
        contextID: TraceContextID?
    ) async {
        await trackScreen(for: .completed, contextID: contextID)
        TraceLog.info(
            "데모 결제가 완료되었습니다.",
            category: "Checkout",
            contextID: contextID,
            metadata: ["amount": .int(59800)]
        )
        await TraceKit.track(
            "checkout_completed",
            contextID: contextID,
            properties: ["amount": .int(59800), "currency": .string("KRW")]
        )
        await TraceKit.endSpan(span, status: .success)
        finish(as: .completed, message: "결제 성공 시나리오가 끝났습니다.")
        await restoreScenarioScreen(contextID: contextID)
    }

    private func completePaymentFailure(
        span: TraceSpanStarted,
        contextID: TraceContextID?
    ) async {
        await trackScreen(for: .failed, contextID: contextID)
        let error = PaymentScenarioError.cardLimitExceeded
        TraceLog.error(
            "데모 결제가 카드 한도 초과로 실패했습니다.",
            category: "Checkout",
            contextID: contextID
        )
        await TraceKit.record(
            error,
            category: "Checkout",
            contextID: contextID,
            metadata: [
                "error_code": .string("CARD_LIMIT_EXCEEDED"),
                "retryable": .bool(true),
            ]
        )
        await TraceKit.track(
            "checkout_failed",
            contextID: contextID,
            properties: ["reason": .string("card_limit_exceeded")]
        )
        await TraceKit.endSpan(span, status: .failure)
        finish(as: .failed, message: "결제 실패 시나리오가 끝났습니다.")
        await restoreScenarioScreen(contextID: contextID)
    }

    private func completeCancellation(
        span: TraceSpanStarted,
        contextID: TraceContextID?
    ) async {
        await trackScreen(for: .cancelled, contextID: contextID)
        TraceLog.info(
            "데모 결제 작업이 취소되었습니다.",
            category: "Checkout",
            contextID: contextID
        )
        await TraceKit.track(
            "checkout_cancelled",
            contextID: contextID,
            properties: ["reason": .string("user_cancelled")]
        )
        await TraceKit.endSpan(span, status: .cancelled)
        finish(as: .cancelled, message: "작업 취소 시나리오가 끝났습니다.")
        await restoreScenarioScreen(contextID: contextID)
    }

    private func trackScreen(
        for step: IntegrationScenarioStep,
        contextID: TraceContextID?
    ) async {
        guard let screenName = step.analyticsScreenName else { return }

        await TraceKit.trackScreen(
            screenName,
            contextID: contextID,
            screenClass: "IntegrationScenariosView",
            properties: ["journey": .string("checkout_demo")]
        )
    }

    private func restoreScenarioScreen(contextID: TraceContextID?) async {
        await TraceKit.trackScreen(
            "IntegrationScenarios",
            contextID: contextID,
            screenClass: "IntegrationScenariosView",
            properties: ["entry": .string("scenario_completed")]
        )
    }
}
