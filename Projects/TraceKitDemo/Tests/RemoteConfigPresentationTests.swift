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

    @Test("A/B variant는 허용된 Remote Config 값만 사용한다")
    func experimentVariantUsesAnAllowlist() {
        #expect(DemoExperimentVariant(remoteValue: "baseline") == .baseline)
        #expect(DemoExperimentVariant(remoteValue: "variant_a") == .variantA)
        #expect(DemoExperimentVariant(remoteValue: " unexpected ") == .baseline)
        #expect(DemoExperimentVariant.baseline.callToActionTitle == "자세히 보기")
        #expect(DemoExperimentVariant.variantA.callToActionTitle == "지금 시작")
    }

    @Test("A/B 노출과 전환은 고정 이벤트 이름과 현재 variant를 사용한다")
    func experimentSignalsUseStableNamesAndProperties() {
        let snapshot = RemoteConfigSnapshot(
            minLevel: .debug,
            samplingRate: 1,
            isCrashlyticsEnabled: true,
            isAnalyticsEnabled: true,
            isPerformanceEnabled: true,
            isSanitizerEnabled: true,
            demoExperimentVariant: .variantA,
            valueSource: .remote,
            fetchState: .success,
            lastFetchTime: nil
        )

        let exposure = snapshot.demoExperimentSignal(for: .exposure)
        let conversion = snapshot.demoExperimentSignal(for: .conversion)

        #expect(exposure.name == "demo_experiment_exposure")
        #expect(conversion.name == "demo_experiment_conversion")
        #expect(exposure.properties["experiment_id"] == .string("remote_config_demo"))
        #expect(exposure.properties["variant_id"] == .string("variant_a"))
        #expect(conversion.properties == exposure.properties)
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

    @Test("Remote Config 화면은 실험 variant와 노출·전환 액션을 제공한다")
    func experimentControlsAreVisibleAndUseTheSceneContext() throws {
        let providerSource = try sourceText(at: "Sources/Infrastructure/FirebaseRemoteConfigProvider.swift")
        let viewSource = try sourceText(at: "Sources/Presentation/SystemHub/SystemHubView.swift")

        #expect(providerSource.contains("\"tracekit_demo_variant\""))
        #expect(viewSource.contains("Text(\"A/B Test\")"))
        #expect(viewSource.contains("Text(\"노출 이벤트 전송\")"))
        #expect(viewSource.contains("Text(\"전환 이벤트 전송\")"))
        #expect(viewSource.contains("contextID: contextID"))
    }

    private func sourceText(at relativePath: String) throws -> String {
        let testsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let projectDirectory = testsDirectory.deletingLastPathComponent()
        return try String(contentsOf: projectDirectory.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
