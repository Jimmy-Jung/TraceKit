// RemoteConfigControlViewModel.swift
// TraceKitDemo
//
// Created by jimmy on 2026-01-22.

import Accessibility
import Foundation
import TraceKit

extension RemoteConfigSnapshot {
    var samplingRatePercentage: String {
        String(format: "%.0f%%", samplingRate * 100)
    }

    func demoExperimentSignal(for action: DemoExperimentAction) -> DemoExperimentSignal {
        DemoExperimentSignal(
            name: action.eventName,
            properties: [
                "experiment_id": .string("remote_config_demo"),
                "variant_id": .string(demoExperimentVariant.rawValue),
            ]
        )
    }
}

enum DemoExperimentAction: Equatable, Sendable {
    case exposure
    case conversion

    var eventName: String {
        switch self {
        case .exposure: "demo_experiment_exposure"
        case .conversion: "demo_experiment_conversion"
        }
    }

    var confirmationText: String {
        switch self {
        case .exposure: "노출 이벤트 전송 요청됨"
        case .conversion: "전환 이벤트 전송 요청됨"
        }
    }
}

struct DemoExperimentSignal: Equatable, Sendable {
    let name: String
    let properties: [String: TraceMetadataValue]
}

/// Remote Config Live Control ViewModel
///
/// Firebase Remote Config를 통한 TraceKit 동적 제어를 시연합니다.
/// Console에서 설정을 변경하고 앱에서 즉시 fetch하여 반영을 확인할 수 있습니다.
@MainActor
final class RemoteConfigControlViewModel: ObservableObject {
    @Published var currentConfig: RemoteConfigSnapshot?
    @Published var isFetching: Bool = false
    @Published var lastFetchStatus: FetchStatus = .notFetched
    @Published var errorMessage: String?
    @Published var isRealtimeEnabled: Bool = false
    @Published var isRemoteConfigAvailable: Bool = false
    @Published var lastExperimentAction: DemoExperimentAction?

    // TraceKitSetup의 공유 인스턴스 사용
    private var remoteConfigManager: FirebaseRemoteConfigManager? {
        TraceKitSetup.remoteConfigManager
    }

    enum FetchStatus {
        case notFetched
        case fetching
        case success
        case failed
        case throttled
        case realtimeUpdate // 실시간 업데이트로 인한 변경

        init(_ state: RemoteConfigFetchState) {
            switch state {
            case .notFetched: self = .notFetched
            case .success: self = .success
            case .failure: self = .failed
            case .throttled: self = .throttled
            }
        }

        var displayText: String {
            switch self {
            case .notFetched: "가져온 기록 없음"
            case .fetching: "가져오는 중..."
            case .success: "성공"
            case .failed: "실패"
            case .throttled: "요청 제한됨"
            case .realtimeUpdate: "자동 업데이트"
            }
        }

        var systemImage: String {
            switch self {
            case .notFetched: "clock"
            case .fetching: "arrow.triangle.2.circlepath"
            case .success: "checkmark.circle.fill"
            case .failed: "xmark.circle.fill"
            case .throttled: "hourglass.circle.fill"
            case .realtimeUpdate: "bolt.horizontal.circle.fill"
            }
        }
    }

    init() {
        // 초기 설정 로드
        Task {
            await loadCurrentConfig()
        }

        // Remote Config 업데이트 알림 구독
        NotificationCenter.default.addObserver(
            forName: .remoteConfigRealtimeDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }

            Task { @MainActor in
                self.lastFetchStatus = .realtimeUpdate
                await self.loadCurrentConfig()
            }
        }
    }

    /// 현재 Remote Config 설정 로드
    func loadCurrentConfig() async {
        guard let remoteConfigManager else {
            applyUnavailableState()
            return
        }

        isRemoteConfigAvailable = true
        errorMessage = nil
        let snapshot = await remoteConfigManager.snapshot()

        currentConfig = snapshot
        isRealtimeEnabled = true
        if lastFetchStatus != .fetching, lastFetchStatus != .realtimeUpdate {
            lastFetchStatus = FetchStatus(snapshot.fetchState)
        }
    }

    /// Remote Config 새로고침 (Fetch & Activate)
    /// 캐시를 무시하고 서버에서 즉시 최신 설정을 가져옵니다.
    func fetchAndActivate() async {
        guard !isFetching else { return }
        guard let remoteConfigManager else {
            applyUnavailableState()
            return
        }

        isFetching = true
        lastFetchStatus = .fetching
        errorMessage = nil

        // 캐시 무시하고 즉시 가져오기
        let snapshot = await remoteConfigManager.fetchAndActivateImmediately()

        currentConfig = snapshot
        lastFetchStatus = FetchStatus(snapshot.fetchState)
        errorMessage = snapshot.fetchState == .failure ? "설정을 가져오는데 실패했습니다" : nil

        isFetching = false
        AccessibilityNotification.Announcement("Remote Config \(lastFetchStatus.displayText)").post()
    }

    private func applyUnavailableState() {
        isRemoteConfigAvailable = false
        isRealtimeEnabled = false
        lastFetchStatus = .notFetched
        errorMessage = "Firebase가 설정되지 않아 Remote Config를 사용할 수 없습니다."
        currentConfig = RemoteConfigSnapshot(
            minLevel: .debug,
            samplingRate: 1.0,
            isCrashlyticsEnabled: false,
            isAnalyticsEnabled: false,
            isPerformanceEnabled: false,
            isSanitizerEnabled: true,
            demoExperimentVariant: .baseline,
            valueSource: .staticValue,
            fetchState: .notFetched,
            lastFetchTime: nil
        )
    }

    /// 긴급 디버깅 모드 시나리오
    func demonstrateEmergencyDebug() {
        // 실제로는 Firebase Console에서 수동으로 변경해야 함
        TraceLog.info(
            "긴급 디버깅 모드 시나리오",
            category: "RemoteConfig",
            metadata: [
                "scenario": .string("emergency_debug"),
                "action": .string("Firebase Console에서 tracekit_min_level을 'verbose'로 변경하세요"),
            ]
        )
    }

    func sendDemoExperiment(
        _ action: DemoExperimentAction,
        contextID: TraceContextID?
    ) async {
        guard let currentConfig else { return }

        let signal = currentConfig.demoExperimentSignal(for: action)
        await TraceKit.track(signal.name, contextID: contextID, properties: signal.properties)
        lastExperimentAction = action
        AccessibilityNotification.Announcement(action.confirmationText).post()
    }

    /// 설정 변경 여부 확인
    func hasConfigChanged(from previous: RemoteConfigSnapshot?) -> Bool {
        guard let previous, let current = currentConfig else {
            return false
        }

        return previous.minLevel != current.minLevel ||
            previous.samplingRate != current.samplingRate ||
            previous.isCrashlyticsEnabled != current.isCrashlyticsEnabled ||
            previous.isAnalyticsEnabled != current.isAnalyticsEnabled ||
            previous.isPerformanceEnabled != current.isPerformanceEnabled ||
            previous.isSanitizerEnabled != current.isSanitizerEnabled ||
            previous.demoExperimentVariant != current.demoExperimentVariant
    }

    /// 마지막 갱신 시간 표시
    var lastFetchTimeDisplay: String {
        guard let fetchTime = currentConfig?.lastFetchTime else {
            return "아직 갱신하지 않음"
        }

        let interval = Date().timeIntervalSince(fetchTime)

        if interval < 60 {
            return "방금 전"
        } else if interval < 3600 {
            let minutes = Int(interval / 60)
            return "\(minutes)분 전"
        } else {
            let hours = Int(interval / 3600)
            return "\(hours)시간 전"
        }
    }
}

extension RemoteConfigValueSource {
    var displayText: String {
        switch self {
        case .remote: "Remote"
        case .defaultValue: "앱 기본값"
        case .staticValue: "정적 기본값"
        case .mixed: "혼합"
        }
    }

    var systemImage: String {
        switch self {
        case .remote: "icloud.and.arrow.down.fill"
        case .defaultValue: "shippingbox.fill"
        case .staticValue: "questionmark.circle"
        case .mixed: "square.stack.3d.up.fill"
        }
    }
}
