// RemoteConfigPresentationTests.swift
// TraceKitDemoTests
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import Testing
@testable import TraceKitDemo

@Suite("Remote Config 상태 표시")
struct RemoteConfigPresentationTests {
    @Test("여러 설정 키의 출처를 하나의 표시 값으로 요약한다")
    func summarizesValueSources() {
        #expect(RemoteConfigValueSource.summarized([.remote, .remote]) == .remote)
        #expect(RemoteConfigValueSource.summarized([.defaultValue, .defaultValue]) == .defaultValue)
        #expect(RemoteConfigValueSource.summarized([.remote, .defaultValue]) == .mixed)
        #expect(RemoteConfigValueSource.summarized([]) == .staticValue)
    }

    @Test("값 출처는 사용자가 구분할 수 있는 텍스트와 아이콘을 제공한다")
    func valueSourcesHaveVisibleCues() {
        #expect(RemoteConfigValueSource.remote.displayText == "Remote")
        #expect(RemoteConfigValueSource.remote.systemImage == "icloud.and.arrow.down.fill")
        #expect(RemoteConfigValueSource.defaultValue.displayText == "앱 기본값")
        #expect(RemoteConfigValueSource.defaultValue.systemImage == "shippingbox.fill")
        #expect(RemoteConfigValueSource.mixed.displayText == "혼합")
    }

    @Test("Fetch 상태는 성공과 미실행을 서로 다른 텍스트와 아이콘으로 표현한다")
    func fetchStatusesHaveVisibleCues() {
        #expect(RemoteConfigControlViewModel.FetchStatus.notFetched.displayText == "가져온 기록 없음")
        #expect(RemoteConfigControlViewModel.FetchStatus.notFetched.systemImage == "clock")
        #expect(RemoteConfigControlViewModel.FetchStatus.success.displayText == "성공")
        #expect(RemoteConfigControlViewModel.FetchStatus.success.systemImage == "checkmark.circle.fill")
        #expect(RemoteConfigControlViewModel.FetchStatus.throttled.displayText == "요청 제한됨")
        #expect(RemoteConfigControlViewModel.FetchStatus.throttled.systemImage == "hourglass.circle.fill")
    }

    @Test("Remote Config 화면은 활성값과 TraceKit 적용값을 구분하고 충분한 텍스트 대비를 유지한다")
    func systemHubExplainsActivatedValuesWithoutDependingOnColor() throws {
        let source = try sourceText(at: "Sources/Presentation/SystemHub/SystemHubView.swift")

        #expect(source.contains("Text(\"활성 Remote 값\")"))
        #expect(source.contains("실제 반영 여부와 다를 수 있습니다"))
        #expect(source.contains("checkmark.circle.fill"))
        #expect(source.contains("xmark.circle"))
        #expect(source.contains(".foregroundStyle(.primary)"))
    }

    @Test("수동 Fetch는 스크롤 마지막 항목으로 표시하고 카드 배경을 만들지 않는다")
    func fetchActionStaysInFormWithoutAnUnnecessaryCard() throws {
        let source = try sourceText(at: "Sources/Presentation/SystemHub/SystemHubView.swift")
        guard
            let fetchActionStart = source.range(of: "Task { await model.fetchAndActivate() }"),
            let fetchActionEnd = source[fetchActionStart.lowerBound...].range(of: ".listRowBackground(Color.clear)")
        else {
            Issue.record("Fetch 액션의 렌더링 범위를 찾을 수 없습니다.")
            return
        }
        let fetchActionSource = source[fetchActionStart.lowerBound ..< fetchActionEnd.upperBound]

        #expect(!source.contains(".safeAreaInset(edge: .bottom)"))
        #expect(fetchActionSource.contains("HStack {"))
        #expect(fetchActionSource.contains("Image(systemName: \"arrow.clockwise\")"))
        #expect(fetchActionSource.contains(".symbolRenderingMode(.monochrome)"))
        #expect(fetchActionSource.contains("Text(\"지금 Fetch\")"))
        #expect(fetchActionSource.contains(".foregroundStyle(.white)"))
        #expect(fetchActionSource.contains(".frame(maxWidth: .infinity, minHeight: 44)"))
        #expect(fetchActionSource.contains(".listRowBackground(Color.clear)"))
    }

    @Test("수동 Fetch와 Firebase 실시간 업데이트를 구분하고 Fetch 상태를 원자적으로 읽는다")
    func fetchFlowKeepsStateAndSeparatesRealtimeUpdates() throws {
        let managerSource = try sourceText(at: "Sources/Infrastructure/FirebaseRemoteConfigManager.swift")
        let providerSource = try sourceText(at: "Sources/Infrastructure/FirebaseRemoteConfigProvider.swift")
        let viewModelSource = try sourceText(
            at: "Sources/Presentation/RemoteConfigControl/RemoteConfigControlViewModel.swift"
        )

        #expect(managerSource.contains("func snapshot() async -> RemoteConfigSnapshot"))
        #expect(managerSource.contains("static let remoteConfigRealtimeDidUpdate"))
        #expect(!managerSource.contains("postUpdateNotification"))
        #expect(providerSource.contains("name: .remoteConfigRealtimeDidUpdate"))
        #expect(viewModelSource.contains("guard !isFetching else { return }"))
        #expect(viewModelSource.contains("lastFetchStatus = FetchStatus(snapshot.fetchState)"))
        #expect(providerSource.contains("(\"tracekit_enable_analytics\", \"mixpanel.analytics\")"))
    }

    private func sourceText(at relativePath: String) throws -> String {
        let testsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let projectDirectory = testsDirectory.deletingLastPathComponent()
        return try String(contentsOf: projectDirectory.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
