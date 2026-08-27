// TraceKitSetup.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import FirebaseCore
import FirebaseCrashlytics
import Foundation
import TraceKit
import UIKit

#if canImport(Sentry)
    import Sentry
#endif

#if canImport(Mixpanel)
    import Mixpanel
#endif

/// 데모 앱의 TraceKit 구성 진입점
///
/// §4.9.1 "앱 초기화 — SwiftUI 앱 풀 스택 구성"의 레퍼런스 구현이다.
///
/// 슬롯 구성:
/// - 로컬 타임라인: InMemory(모든 semantic channel)
/// - 로깅: OSLog · File(bounded buffer)
/// - 크래시/에러: Firebase Crashlytics (에러 + breadcrumb + 사용자 컨텍스트)
/// - 분석: Firebase Analytics
/// - 제품 분석: Mixpanel (설정 파일이 있을 때)
/// - 성능: Firebase Performance (spanStarted/spanEnded lifecycle)
/// - 제어 평면: Firebase Remote Config provider
/// - 진단 입력: MetricKit source
enum TraceKitSetup {
    static let crashPreserver = CrashTracePreserver(preserveCount: 100)

    @MainActor
    private(set) static var isFirebaseConfigured = false

    @MainActor
    private(set) static var isMixpanelConfigured = false

    @MainActor
    private(set) static var recoveredCrashLogs: [TraceMessage] = []

    @MainActor
    private static var cachedRemoteConfigManager: FirebaseRemoteConfigManager?

    /// 성능 어댑터 — 앱 종료 시 열린 native handle 정리를 위해 유지한다 (리뷰 M3)
    @MainActor
    private static var performanceDestination: FirebasePerformanceTraceDestination?

    #if canImport(Mixpanel)
        /// Mixpanel Feature Flags provider — 수동 갱신을 위해 유지한다.
        @MainActor
        private(set) static var mixpanelFlagsProvider: MixpanelFlagsConfigProvider?

        /// 제어 평면을 Mixpanel Feature Flags로 쓸지 판정한다.
        ///
        /// 슬롯이 하나이므로 Firebase Remote Config와 동시에 쓸 수 없다.
        /// Firebase가 구성되지 않았거나 `-TraceKitControlPlaneMixpanel`을 넘겼을 때만 쓴다.
        @MainActor
        static func usesMixpanelControlPlane(
            firebaseReady: Bool,
            arguments: [String] = ProcessInfo.processInfo.arguments
        ) -> Bool {
            arguments.contains("-TraceKitControlPlaneMixpanel") || !firebaseReady
        }
    #endif

    #if canImport(Sentry)
        /// Sentry 어댑터 — 크래시 슬롯 2번째 벤더 (DoD 2 추상화 검증)
        @MainActor
        private static var sentryDestination: SentryTraceDestination?
    #endif

    @MainActor
    private static var terminationObserver: NSObjectProtocol?

    @MainActor
    private static var configurationTask: Task<Void, Never>?

    @MainActor
    static var remoteConfigManager: FirebaseRemoteConfigManager? {
        guard isFirebaseConfigured else { return nil }

        if cachedRemoteConfigManager == nil {
            cachedRemoteConfigManager = FirebaseRemoteConfigManager()
        }
        return cachedRemoteConfigManager
    }

    // MARK: - 구성

    @MainActor
    static func configure() async {
        if let configurationTask {
            await configurationTask.value
            return
        }

        let task = Task { await performConfiguration() }
        configurationTask = task
        await task.value
    }

    @MainActor
    private static func performConfiguration() async {
        let firebaseReady = configureFirebase()
        isFirebaseConfigured = firebaseReady

        let mixpanelReady = configureMixpanel()
        isMixpanelConfigured = mixpanelReady

        if !firebaseReady {
            cachedRemoteConfigManager = nil
        }

        await checkPreviousCrash()

        // ① 개인정보 경계 — 빌더에서 고정, 프로세스 수명 동안 불변 (원칙 8)
        //    Remote Config가 이 경계를 완화할 수 없다 (R-5)
        var privacy = TracePrivacyPolicy(
            allowsUserIdentifier: true,
            allowsPersistence: true,
            unknownErrorPolicy: .replaceWithSafeEnvelope
        )
        // 마스킹 스위치는 런타임 설정이 아니라 빌드 시점 결정이다.
        // DEBUG 전용 — Release에 남기면 로컬 도구로 트리거 가능한 킬스위치가 된다 (리뷰 M1).
        #if DEBUG
            if LaunchArgumentParser.isMaskingDisabled() {
                privacy = privacy.with(sanitizer: nil)
            }
        #endif

        await TraceKit.info(
            "초기화 전 버퍼링",
            category: "Bootstrap",
            metadata: ["phase": .string("preconfigure")]
        )

        let inMemoryDestination = InMemoryTraceDestination(stream: TraceStream.shared)
        var builder = TraceKitBuilder()
            .withPrivacyPolicy(privacy)
            .withConfiguration(.debug)
            .withDefaultContextProvider(environment: .debug)
            .withCrashPreserver(crashPreserver)
            .applyLaunchArguments()
            // ② 로깅 슬롯 — 코어 내장. 파일만 bounded buffer (M-8)
            .addLogDestination(
                OSTraceDestination(
                    subsystem: "com.tracekit.TraceKitDemo",
                    formatter: PrettyTraceFormatter.verbose
                ),
                policy: DestinationPolicy(minimumLevel: .debug)
            )
            .addLogDestination(
                FileTraceDestination(
                    fileManager: TraceFileManager(baseDirectory: nil, retentionPolicy: .default)
                ),
                policy: DestinationPolicy(minimumLevel: .debug),
                buffering: .bounded(maxCount: 100, flushEvery: 5)
            )
            .addLogDestination(inMemoryDestination)
            .addErrorDestination(inMemoryDestination)
            .addAnalyticsDestination(inMemoryDestination)
            .addPerformanceDestination(inMemoryDestination)
            .addUserContextDestination(inMemoryDestination)
            .addDiagnosticDestination(inMemoryDestination)

        if firebaseReady {
            // ③ 벤더 슬롯 — 어댑터는 앱 Infrastructure 소유 (DIP)
            //    같은 identifier의 두 채널은 하나의 ordered lane을 공유한다.
            let crashlytics = FirebaseCrashlyticsTraceDestination()

            let performance = FirebasePerformanceTraceDestination()
            performanceDestination = performance

            builder = builder
                .addLogDestination(crashlytics, policy: DestinationPolicy(minimumLevel: .debug))
                .addErrorDestination(crashlytics, policy: DestinationPolicy(minimumLevel: .warning))
                .addUserContextDestination(crashlytics)
                .addAnalyticsDestination(FirebaseAnalyticsTraceDestination())
                .addPerformanceDestination(performance)

            if let manager = remoteConfigManager {
                // ④ 제어 평면 슬롯 — Firebase가 빠져도 provider만 갈아끼우면 된다 (§4.6)
                builder = builder.withConfigProvider(manager.configProvider)
            }
        }

        #if canImport(Mixpanel)
            if mixpanelReady {
                let mixpanel = MixpanelTraceDestination(allowedUserPropertyKeys: ["plan"])
                builder = builder
                    .addAnalyticsDestination(mixpanel)
                    .addUserContextDestination(mixpanel)

                // ④-b 제어 평면 슬롯의 두 번째 구현. 슬롯은 하나뿐이므로 Firebase와 함께
                //     쓸 수 없다. Firebase가 없거나 실행 인자로 지정했을 때만 이쪽을 쓴다.
                if usesMixpanelControlPlane(firebaseReady: firebaseReady) {
                    let provider = MixpanelFlagsConfigProvider()
                    mixpanelFlagsProvider = provider
                    builder = builder.withConfigProvider(provider)
                    print("✅ [Mixpanel] 제어 평면 슬롯을 Feature Flags로 구성")
                }
            }
        #endif

        // ③-b Sentry 슬롯 — Resources/Sentry.plist(DSN)가 있을 때만 활성.
        //     GoogleService-Info와 같은 파일 존재 게이트 패턴.
        //     같은 identifier의 네 채널이 하나의 ordered lane을 공유한다 (§4.9.10).
        #if canImport(Sentry)
            if configureSentry() {
                let sentry = SentryTraceDestination()
                sentryDestination = sentry

                builder = builder
                    .addLogDestination(sentry, policy: DestinationPolicy(minimumLevel: .info))
                    .addErrorDestination(
                        sentry,
                        policy: DestinationPolicy(
                            minimumLevel: .warning,
                            sampleRate: 1.0,
                            rateLimit: .perMinute(60) // 이벤트 과금 벤더 — 크래시 루프 방어 (§4.5)
                        )
                    )
                    .addPerformanceDestination(sentry)
                    .addUserContextDestination(sentry)
            }
        #endif

        _ = await builder.buildAsShared()

        // Mixpanel Feature Flags에는 realtime listener가 없다. 최초 1회는 직접 받아온다.
        #if canImport(Mixpanel)
            if let provider = mixpanelFlagsProvider {
                await provider.refresh()
            }
        #endif

        // ⑤ 크래시 마커 — 명시적 옵트인. sigaction 체이닝으로 벤더 핸들러와 공존 (C-2)
        await TraceKit.installSignalHandlers()

        // scene 종료 시 화면 컨텍스트 정리 — 저장소 무한 성장 방지 (리뷰 M4)
        TraceScreenContextLifecycle.startObservingSceneDisconnects()

        // 앱 종료 시 열린 스팬 native handle 정리 (리뷰 M3)
        if terminationObserver == nil {
            terminationObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { await performanceDestination?.cancelOpenTraces() }
                #if canImport(Sentry)
                    Task { await sentryDestination?.cancelOpenTransactions() }
                #endif
            }
        }

        // ⑥ OOM·hang 진단 입력 source (§3.4)
        //    벤더 SDK가 같은 MetricKit payload를 자동 수집한다면 진단 destination 등록을
        //    생략해 이중 보고를 막는다. 데모는 InMemory destination만 등록해
        //    payload를 로컬 timeline에서 확인한다.
        MetricKitDiagnosticSource.shared.start()

        if let manager = remoteConfigManager {
            await manager.fetchAndActivate()
        }

        await TraceKit.info("TraceKit 구성 완료", category: "TraceKit", metadata: [
            "firebase": .bool(firebaseReady),
            "mixpanel": .bool(mixpanelReady),
        ])
    }

    // MARK: - Firebase

    @MainActor
    private static func configureFirebase() -> Bool {
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else {
            print("ℹ️ [Firebase] GoogleService-Info.plist 없음, Firebase 연동 비활성화")
            return false
        }

        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }

        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(true)
        return true
    }

    // MARK: - Sentry

    #if canImport(Sentry)
        /// Sentry SDK 초기화. `Resources/Sentry.plist`의 DSN이 있어야 활성.
        ///
        /// - Note: Sentry의 자체 크래시 핸들러는 기본값 그대로 둔다.
        ///   TraceKit 시그널 핸들러가 sigaction 체이닝으로 공존한다(C-2) —
        ///   실기기 공존 검증(DoD 4)이 바로 이 조합을 대상으로 한다.
        @MainActor
        private static func configureSentry() -> Bool {
            guard
                let url = Bundle.main.url(forResource: "Sentry", withExtension: "plist"),
                let data = try? Data(contentsOf: url),
                let plist = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil
                ) as? [String: Any],
                let dsn = plist["DSN"] as? String,
                !dsn.isEmpty,
                !dsn.contains("examplePublicKey") // example 파일 그대로 복사한 경우 방어
            else {
                print("ℹ️ [Sentry] Sentry.plist 없음 또는 DSN 미설정, Sentry 슬롯 비활성")
                return false
            }

            SentrySDK.start { options in
                options.dsn = dsn
                // 스팬이 실제 전송되려면 트레이싱 샘플링이 필요하다 (기본 0 = 비활성)
                options.tracesSampleRate = 1.0
                // 화면·터치 자동 계측은 켜지 않는다 — TraceKit 수동 계측과의
                // 이중 집계 방지 (원칙 3, ADAPTER_GUIDE §2-5)
                options.enableAutoPerformanceTracing = false
                options.enableUserInteractionTracing = false
            }

            print("✅ [Sentry] 초기화 완료")
            return true
        }
    #endif

    // MARK: - Mixpanel

    @MainActor
    private static func configureMixpanel() -> Bool {
        #if canImport(Mixpanel)
            guard
                let url = Bundle.main.url(forResource: "MixpanelConfig", withExtension: "plist"),
                let data = try? Data(contentsOf: url),
                let plist = try? PropertyListSerialization.propertyList(
                    from: data, options: [], format: nil
                ) as? [String: Any],
                let rawToken = plist[mixpanelTokenKey] as? String
            else {
                print("ℹ️ [Mixpanel] MixpanelConfig.plist 없음, Mixpanel 슬롯 비활성")
                return false
            }

            let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty, token != "YOUR_MIXPANEL_PROJECT_TOKEN" else {
                print("ℹ️ [Mixpanel] Project Token 미설정, Mixpanel 슬롯 비활성")
                return false
            }

            // featureFlagsEnabled는 짧은 initialize 오버로드에 없다. 기본값이 false라
            // options로 초기화해야 flags API가 원격 값을 받아온다.
            let mixpanel = Mixpanel.initialize(
                options: MixpanelOptions(
                    token: token,
                    trackAutomaticEvents: false,
                    featureFlagsEnabled: true
                )
            )
            // 6.3.0에는 생성 시점 옵션이 없어 초기화 직후 적용한다. 이전 실행의 pending queue까지
            // 무조건 ip=0으로 보장해야 하는 제품은 proxy 또는 해당 옵션을 지원하는 SDK가 필요하다.
            mixpanel.useIPAddressForGeoLocation = false
            print("✅ [Mixpanel] 초기화 완료")
            return true
        #else
            return false
        #endif
    }

    private static var mixpanelTokenKey: String {
        #if DEBUG
            "DebugToken"
        #else
            "ReleaseToken"
        #endif
    }

    // MARK: - 크래시 복구

    @MainActor
    private static func checkPreviousCrash() async {
        do {
            guard let logs = try await crashPreserver.recover() else { return }
            recoveredCrashLogs = logs
            print("⚠️ [CrashTracePreserver] 이전 크래시 감지: \(logs.count)개 로그 복구됨")
        } catch {
            print("⚠️ [CrashTracePreserver] 크래시 로그 복구 실패: \(error)")
        }
    }

    @MainActor
    static func clearRecoveredCrashLogs() {
        recoveredCrashLogs = []
    }

    static var logDirectory: URL {
        let cachesDirectory = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return cachesDirectory.appendingPathComponent("Logs", isDirectory: true)
    }
}
