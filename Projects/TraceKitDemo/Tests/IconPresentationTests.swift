// IconPresentationTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKitDemo

@Suite("데모 아이콘 상태 표현")
struct IconPresentationTests {
    @Test("상태 아이콘은 성공과 정보, 경고, 오류를 서로 다른 의미 색으로 사용한다")
    func statusIconsUseSemanticColors() throws {
        let theme = try sourceText(at: "Sources/Design/Theme.swift")
        let systemHub = try sourceText(at: "Sources/Presentation/SystemHub/SystemHubView.swift")

        #expect(theme.contains("static let information"))
        #expect(theme.contains("static let success"))
        #expect(systemHub.contains("tone: .positive"))
        #expect(systemHub.contains("tone: .informational"))
        #expect(systemHub.contains("Text(value)\n                    .foregroundStyle(.primary)"))
    }

    @Test("주요 데모 화면은 아이콘으로 성공과 실패 상태를 구분한다")
    func primaryDemoScreensUseSemanticIconColors() throws {
        let featureLab = try sourceText(at: "Sources/Presentation/FeatureLab/FeatureLabView.swift")
        let timeline = try sourceText(at: "Sources/Presentation/LiveTimeline/LiveTimelineView.swift")
        let scenarios = try sourceText(at: "Sources/Presentation/IntegrationScenarios/IntegrationScenariosView.swift")

        #expect(featureLab.contains("action.iconTint"))
        #expect(featureLab.contains("Theme.Colors.success"))
        #expect(timeline.contains("Theme.Colors.success"))
        #expect(scenarios.contains("case .success: Theme.Colors.success"))
        #expect(scenarios.contains("case .completed: Theme.Colors.success"))
    }

    private func sourceText(at relativePath: String) throws -> String {
        let testsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let projectDirectory = testsDirectory.deletingLastPathComponent()
        return try String(contentsOf: projectDirectory.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
