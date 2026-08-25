// IntegrationScenariosView.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import SwiftUI

struct IntegrationScenariosView: View {
    @SwiftUI.Environment(\.traceContextID) private var contextID
    @State private var model = IntegrationScenariosModel()
    @State private var scenarioTask: Task<Void, Never>?

    private let onShowTimeline: () -> Void

    init(onShowTimeline: @escaping () -> Void = {}) {
        self.onShowTimeline = onShowTimeline
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    introduction
                    scenarioPicker
                    progressSection
                    verificationNotice
                }
                .padding(Theme.Spacing.md)
            }
            .background(Theme.Colors.background)
            .navigationTitle("통합 시나리오")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onShowTimeline) {
                        Label("타임라인", systemImage: "waveform.path.ecg")
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint("TraceKit이 로컬에서 수신한 항목을 확인합니다.")
                }
            }
        }
        .trackScreen(
            "IntegrationScenarios",
            contextID: contextID,
            screenClass: "IntegrationScenariosView"
        )
        .onDisappear {
            scenarioTask?.cancel()
            scenarioTask = nil
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("실제 TraceKit API 흐름", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.title2.bold())
                .foregroundStyle(Theme.Colors.textPrimary)

            Text("로그, 이벤트, Typed Error와 Span을 하나의 사용자 흐름에서 실행합니다.")
                .font(.body)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scenarioPicker: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("시나리오 선택")
                .font(.headline)

            ForEach(IntegrationScenario.allCases) { scenario in
                Button {
                    start(scenario)
                } label: {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: scenario.symbol)
                            .font(.title2)
                            .foregroundStyle(scenario.tint)
                            .frame(width: 32)

                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(scenario.title)
                                .font(.headline)
                                .foregroundStyle(Theme.Colors.textPrimary)

                            Text(scenario.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }

                        Spacer(minLength: Theme.Spacing.sm)

                        Image(systemName: "play.fill")
                            .foregroundStyle(Theme.Colors.accent)
                    }
                    .padding(Theme.Spacing.md)
                    .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                    .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Radius.md)
                            .stroke(Theme.Colors.border, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.isRunning)
                .accessibilityLabel("\(scenario.title) 시나리오 실행")
                .accessibilityHint(scenario.subtitle)
            }
        }
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text("시나리오 진행 상태")
                    .font(.headline)

                Spacer()

                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("시나리오 실행 중")
                }
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: model.step.symbol)
                        .foregroundStyle(model.step.tint)

                    Text(model.step.title)
                        .font(.headline)
                }

                Text(model.statusMessage)
                    .font(.body)
                    .foregroundStyle(Theme.Colors.textSecondary)

                ProgressView(value: model.progress)
                    .tint(model.step.tint)
                    .accessibilityLabel("시나리오 진행률")
                    .accessibilityValue("\(Int(model.progress * 100))퍼센트")
            }
            .padding(Theme.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.md))

            if model.isRunning {
                Button(role: .cancel, action: cancelScenario) {
                    Label("현재 시나리오 취소", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            } else if model.step != .idle {
                Button(action: model.reset) {
                    Label("진행 상태 초기화", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var verificationNotice: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("확인 범위", systemImage: "info.circle.fill")
                .font(.headline)

            Text("이 화면은 시나리오 진행 상태만 표시합니다. TraceKit의 로컬 수신 결과는 타임라인에서, 외부 destination 수신 여부는 각 벤더 콘솔에서 확인하세요.")
                .font(.body)
                .foregroundStyle(Theme.Colors.textSecondary)

            Button(action: onShowTimeline) {
                Label("로컬 타임라인 보기", systemImage: "arrow.right.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(Theme.Spacing.md)
        .background(Theme.Colors.accentMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md))
    }

    private func start(_ scenario: IntegrationScenario) {
        scenarioTask?.cancel()
        scenarioTask = Task {
            await model.run(scenario, contextID: contextID)
            scenarioTask = nil
        }
    }

    private func cancelScenario() {
        scenarioTask?.cancel()
    }
}

private extension IntegrationScenario {
    var tint: Color {
        switch self {
        case .success: Theme.Colors.success
        case .paymentFailure: Theme.Colors.error
        case .cancellation: Theme.Colors.warning
        }
    }
}

private extension IntegrationScenarioStep {
    var symbol: String {
        switch self {
        case .idle: "circle"
        case .browsing: "magnifyingglass"
        case .cart: "cart.fill"
        case .payment: "creditcard.fill"
        case .completed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .cancelled: "stop.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .completed: Theme.Colors.success
        case .failed: Theme.Colors.error
        case .cancelled: Theme.Colors.warning
        case .idle, .browsing, .cart, .payment: Theme.Colors.accent
        }
    }
}

#Preview {
    IntegrationScenariosView()
}
