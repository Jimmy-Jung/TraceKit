// FeatureLabView.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import SwiftUI
import TraceKit

struct FeatureLabView: View {
    @SwiftUI.Environment(\.traceContextID) private var contextID
    @ScaledMetric(relativeTo: .body) private var minimumCardWidth: CGFloat = 280
    @State private var model = FeatureLabModel()

    private let onShowTimeline: () -> Void

    init(onShowTimeline: @escaping () -> Void) {
        self.onShowTimeline = onShowTimeline
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading) {
                    contextSection

                    ForEach(FeatureLabGroup.allCases) { group in
                        featureSection(group)
                    }
                }
                .padding()
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Feature Lab")
            .safeAreaInset(edge: .bottom) {
                timelineButton
            }
        }
        .trackScreen(
            "FeatureLab",
            contextID: contextID,
            screenClass: "FeatureLabView",
            properties: ["entry": .string("feature_tab")]
        )
    }

    private var contextSection: some View {
        VStack(alignment: .leading) {
            Text("TraceKit 기능을 직접 실행하고 정제된 signal을 Timeline에서 비교하세요.")
                .font(.body)
                .foregroundStyle(.secondary)

            LabeledContent("Context ID") {
                Text(contextID?.rawValue ?? "연결 대기")
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
    }

    private func featureSection(_ group: FeatureLabGroup) -> some View {
        VStack(alignment: .leading) {
            Text(group.title)
                .font(.title2.bold())

            Text(group.description)
                .font(.body)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumCardWidth))]) {
                ForEach(FeatureLabAction.actions(in: group)) { action in
                    FeatureLabActionCard(
                        action: action,
                        status: model.status(for: action.id)
                    ) {
                        Task {
                            await model.run(action, contextID: contextID)
                        }
                    }
                }
            }
        }
        .padding(.vertical)
    }

    private var timelineButton: some View {
        Button(action: onShowTimeline) {
            Label("Timeline에서 확인", systemImage: "list.bullet.rectangle")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .padding()
        .background(.bar)
        .accessibilityHint("실행 요청의 실제 pipeline 수신 결과를 엽니다.")
    }
}

private struct FeatureLabActionCard: View {
    let action: FeatureLabAction
    let status: FeatureLabRequestStatus?
    let onRun: () -> Void

    var body: some View {
        Button(action: onRun) {
            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    Image(systemName: action.systemImage)
                        .font(.title2)
                        .foregroundStyle(action.iconTint)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading) {
                        Text(action.title)
                            .font(.headline)
                            .foregroundStyle(.primary)

                        Text(action.channel.rawValue)
                            .font(.footnote.monospaced())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "play.fill")
                        .font(.body)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }

                Text(action.description)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let status {
                    Label {
                        Text(status.title)
                            .foregroundStyle(.primary)
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(Theme.Colors.information)
                    }
                    .font(.subheadline.weight(.semibold))

                    Text(FeatureLabRequestStatus.timelineHint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding()
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(uiColor: .separator), lineWidth: 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(action.title), \(action.description)")
        .accessibilityValue(status?.title ?? "")
        .accessibilityHint("두 번 탭하여 실행하고 Timeline에서 결과를 확인합니다.")
    }
}

private extension FeatureLabAction {
    var iconTint: Color {
        if let logLevel {
            return logLevel.color
        }

        switch id {
        case .analyticsEvent, .screenView, .manualSpan:
            return Theme.Colors.information
        case .userLogin, .measureSuccess:
            return Theme.Colors.success
        case .userLogout:
            return Theme.Colors.textSecondary
        case .typedError, .measureFailure:
            return Theme.Colors.error
        case .measureCancellation, .diagnostic, .privacyPayload:
            return Theme.Colors.warning
        case .logVerbose, .logDebug, .logInfo, .logWarning, .logError, .logFatal:
            return Theme.Colors.textSecondary
        }
    }
}

#Preview {
    FeatureLabView(onShowTimeline: {})
        .environment(\.traceContextID, TraceContextID("feature-lab-preview"))
}
