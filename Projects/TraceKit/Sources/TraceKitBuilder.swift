// TraceKitBuilder.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 빌드 단계에서 발견한 구성 오류
public enum TraceBuilderError: Error, Sendable, Equatable {
    /// 같은 identifier가 같은 채널에 두 번 등록됨
    ///
    /// 서로 다른 채널에 같은 identifier를 등록하는 것은 정상입니다 —
    /// 하나의 ordered lane을 공유한다는 뜻입니다.
    case duplicateRegistration(identifier: String, channel: TraceChannel)

    /// 목적지가 하나도 없음
    case noDestinations
}

extension TraceBuilderError: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .duplicateRegistration(identifier, channel):
            return "destination identifier '\(identifier)'가 \(channel.rawValue) 채널에 중복 등록되었습니다"
        case .noDestinations:
            return "등록된 destination이 없습니다"
        }
    }
}

/// TraceKit 구성 빌더
///
/// 어댑터가 실제로 지원하는 채널에만 등록합니다. 지원하지 않는 채널에 넘기면
/// 프로토콜 conformance가 없어 **컴파일 에러**가 납니다(ISP).
///
/// ```swift
/// await TraceKitBuilder()
///     .withPrivacyPolicy(privacy)
///     .withConfigProvider(FirebaseRemoteConfigProvider())
///     .addLogDestination(ConsoleTraceDestination(), policy: .init(minimumLevel: .debug))
///     .addLogDestination(
///         FileTraceDestination(fileManager: fileManager),
///         buffering: .bounded(maxCount: 100, flushEvery: 5)
///     )
///     .addErrorDestination(crashlytics, policy: .init(minimumLevel: .warning))
///     .addUserContextDestination(crashlytics)
///     .buildAsShared()
/// ```
///
/// - Note: 값 타입입니다. 체이닝은 사본을 반환하므로 `@unchecked Sendable` 우회가 없습니다(M-9).
///
/// - Warning: **identifier는 전역 고유해야 합니다.** 같은 identifier를 서로 다른 채널에
///   등록하면 같은 어댑터로 간주해 하나의 등록·하나의 ordered lane으로 병합합니다.
///   서로 다른 어댑터 인스턴스에 실수로 같은 identifier를 주면 무음 병합됩니다 —
///   빌더는 인스턴스 동일성을 검증할 수 없습니다(값 타입 어댑터 허용). 같은 채널의
///   중복만 빌드 단계에서 거부됩니다.
public struct TraceKitBuilder: Sendable {
    // MARK: - State

    private var registrations: [TraceRouter.Registration] = []
    private var errors: [TraceBuilderError] = []

    private var privacyPolicy: TracePrivacyPolicy = .default
    private var configuration: TraceRuntimeConfiguration = .default
    private var configProvider: (any TraceConfigProvider)?
    private var contextProvider: (any UserContextProvider)?
    private var defaultContextProviderEnvironment: Environment?
    private var crashPreserver: CrashTracePreserver?
    private var crashPreserveCount: Int?
    private var shouldApplyLaunchArguments = false

    public init() {}

    // MARK: - 경계·설정

    /// 개인정보 경계를 고정한다. 이후 원격 설정으로 완화할 수 없다(R-5).
    public func withPrivacyPolicy(_ policy: TracePrivacyPolicy) -> Self {
        var copy = self
        copy.privacyPolicy = policy
        return copy
    }

    /// 초기 런타임 설정
    public func withConfiguration(_ configuration: TraceRuntimeConfiguration) -> Self {
        var copy = self
        copy.configuration = configuration
        return copy
    }

    /// 제어 평면 provider를 구독한다.
    public func withConfigProvider(_ provider: any TraceConfigProvider) -> Self {
        var copy = self
        copy.configProvider = provider
        return copy
    }

    /// Launch Argument 오버라이드 적용 (설정 + 마스킹 스위치)
    public func applyLaunchArguments() -> Self {
        var copy = self
        copy.shouldApplyLaunchArguments = true
        return copy
    }

    // MARK: - 채널별 등록

    /// 로그·breadcrumb 채널에 등록
    public func addLogDestination(
        _ destination: any TraceLogDestination,
        policy: DestinationPolicy = .unrestricted,
        buffering: TraceLogBufferingPolicy = .immediate
    ) -> Self {
        register(
            identifier: destination.identifier,
            channel: .log,
            policy: policy
        ) { registration in
            registration.log = destination
            registration.buffering = buffering
        }
    }

    /// 에러 채널에 등록
    public func addErrorDestination(
        _ destination: any TraceErrorDestination,
        policy: DestinationPolicy = .unrestricted
    ) -> Self {
        register(identifier: destination.identifier, channel: .error, policy: policy) {
            $0.error = destination
        }
    }

    /// 분석 채널에 등록
    public func addAnalyticsDestination(
        _ destination: any TraceAnalyticsDestination,
        policy: DestinationPolicy = .unrestricted
    ) -> Self {
        register(identifier: destination.identifier, channel: .analytics, policy: policy) {
            $0.analytics = destination
        }
    }

    /// 성능 채널에 등록
    public func addPerformanceDestination(
        _ destination: any TracePerformanceDestination,
        policy: DestinationPolicy = .unrestricted
    ) -> Self {
        register(identifier: destination.identifier, channel: .performance, policy: policy) {
            $0.performance = destination
        }
    }

    /// 사용자 컨텍스트 채널에 등록
    public func addUserContextDestination(
        _ destination: any TraceUserContextDestination,
        policy: DestinationPolicy = .unrestricted
    ) -> Self {
        register(identifier: destination.identifier, channel: .userContext, policy: policy) {
            $0.userContext = destination
        }
    }

    /// OS 진단 채널에 등록
    public func addDiagnosticDestination(
        _ destination: any TraceDiagnosticDestination,
        policy: DestinationPolicy = .unrestricted
    ) -> Self {
        register(identifier: destination.identifier, channel: .diagnostic, policy: policy) {
            $0.diagnostic = destination
        }
    }

    // MARK: - 코어 내장 목적지

    /// 콘솔 목적지 추가
    public func addConsole(
        minLevel: TraceLevel = .verbose,
        formatter: TraceFormatter = PrettyTraceFormatter.standard
    ) -> Self {
        addLogDestination(
            ConsoleTraceDestination(formatter: formatter),
            policy: DestinationPolicy(minimumLevel: minLevel)
        )
    }

    /// OSLog 목적지 추가
    @available(iOS 14.0, macOS 11.0, tvOS 14.0, watchOS 7.0, *)
    public func addOSLog(
        subsystem: String = Bundle.main.bundleIdentifier ?? "com.tracekit",
        minLevel: TraceLevel = .verbose,
        formatter: TraceFormatter? = nil
    ) -> Self {
        addLogDestination(
            OSTraceDestination(subsystem: subsystem, formatter: formatter),
            policy: DestinationPolicy(minimumLevel: minLevel)
        )
    }

    /// 파일 목적지 추가
    public func addFile(
        minLevel: TraceLevel = .verbose,
        retentionPolicy: TraceFileRetentionPolicy = .default,
        buffering: TraceLogBufferingPolicy = .bounded(maxCount: 100, flushEvery: 5)
    ) -> Self {
        let fileManager = TraceFileManager(baseDirectory: nil, retentionPolicy: retentionPolicy)
        return addLogDestination(
            FileTraceDestination(fileManager: fileManager),
            policy: DestinationPolicy(minimumLevel: minLevel),
            buffering: buffering
        )
    }

    // MARK: - 부가 구성 요소

    /// 사용자 컨텍스트 제공자 설정
    public func withContextProvider(_ provider: any UserContextProvider) -> Self {
        var copy = self
        copy.contextProvider = provider
        copy.defaultContextProviderEnvironment = nil
        return copy
    }

    /// 기본 컨텍스트 제공자 사용 (앱·디바이스 정보 자동 수집)
    public func withDefaultContextProvider(environment: Environment = .debug) -> Self {
        var copy = self
        copy.defaultContextProviderEnvironment = environment
        copy.contextProvider = nil
        return copy
    }

    /// 크래시 로그 보존 활성화
    public func withCrashPreservation(count: Int = 50) -> Self {
        var copy = self
        copy.crashPreserveCount = count
        copy.crashPreserver = nil
        return copy
    }

    /// 외부에서 생성한 크래시 보존기 주입
    public func withCrashPreserver(_ preserver: CrashTracePreserver) -> Self {
        var copy = self
        copy.crashPreserver = preserver
        copy.crashPreserveCount = nil
        return copy
    }

    // MARK: - 검증

    /// 구성 오류 목록. 비어 있어야 정상이다.
    public func validate() -> [TraceBuilderError] {
        registrations.isEmpty ? errors + [.noDestinations] : errors
    }

    /// 등록된 목적지 identifier 목록
    public var registeredIdentifiers: Set<String> {
        Set(registrations.map(\.identifier))
    }

    // MARK: - Build

    /// 독립 인스턴스 빌드 (테스트·서브시스템용)
    @TraceKitActor
    public func build() async -> TraceKit {
        await makeInstance(ownsFilterSnapshot: false)
    }

    /// 공유 인스턴스로 빌드
    ///
    /// 빌드 직후 초기화 전에 쌓인 pending 호출을 원래 순서로 재생합니다(H-3).
    @TraceKitActor
    @discardableResult
    public func buildAsShared() async -> TraceKit {
        let instance = await makeInstance(ownsFilterSnapshot: true)
        await TraceKit.setShared(instance)
        return instance
    }

    // MARK: - Private

    private func register(
        identifier: String,
        channel: TraceChannel,
        policy: DestinationPolicy,
        assign: (inout TraceRouter.Registration) -> Void
    ) -> Self {
        var copy = self

        if let index = copy.registrations.firstIndex(where: { $0.identifier == identifier }) {
            guard !copy.registrations[index].channels.contains(channel) else {
                copy.errors.append(.duplicateRegistration(identifier: identifier, channel: channel))
                return copy
            }
            assign(&copy.registrations[index])
            copy.registrations[index].basePolicies[channel] = policy
            return copy
        }

        var registration = TraceRouter.Registration(identifier: identifier)
        assign(&registration)
        registration.basePolicies[channel] = policy
        copy.registrations.append(registration)
        return copy
    }

    @TraceKitActor
    private func makeInstance(ownsFilterSnapshot: Bool) async -> TraceKit {
        // Release에서도 동일하게 실패해야 한다. assert는 Release에서 제거되어
        // destination 0개 인스턴스가 무음으로 빌드되고, 그 경고는 갈 곳조차 없다.
        // 구성 오류는 시작 시점에 결정적으로 드러나는 프로그래머 오류이므로 fail-fast.
        let configurationErrors = validate()
        precondition(
            configurationErrors.isEmpty,
            "TraceKit 구성 오류: \(configurationErrors.map(\.description).joined(separator: ", "))"
        )

        var finalConfiguration = configuration
        var finalPrivacyPolicy = privacyPolicy

        if shouldApplyLaunchArguments {
            if let parsed = LaunchArgumentParser.parse(base: finalConfiguration) {
                finalConfiguration = parsed
            }
            // -disableMasking은 DEBUG 빌드에서만 반영한다. Release 바이너리에 남기면
            // 로컬 도구(simctl launch --args, 재서명)로 트리거 가능한 마스킹 킬스위치가 된다.
            #if DEBUG
                if LaunchArgumentParser.isMaskingDisabled() {
                    finalPrivacyPolicy = finalPrivacyPolicy.with(sanitizer: nil)
                }
            #endif
        }

        let resolvedContextProvider: (any UserContextProvider)?
        if let contextProvider {
            resolvedContextProvider = contextProvider
        } else if let environment = defaultContextProviderEnvironment {
            resolvedContextProvider = await DefaultUserContextProvider(environment: environment)
        } else {
            resolvedContextProvider = nil
        }

        let resolvedCrashPreserver: CrashTracePreserver?
        if let crashPreserver {
            resolvedCrashPreserver = crashPreserver
        } else if let crashPreserveCount {
            resolvedCrashPreserver = CrashTracePreserver(preserveCount: crashPreserveCount)
        } else {
            resolvedCrashPreserver = nil
        }

        let router = TraceRouter(registrations: registrations)
        let instance = TraceKit(
            router: router,
            privacyPolicy: finalPrivacyPolicy,
            configuration: .default,
            contextProvider: resolvedContextProvider,
            crashPreserver: resolvedCrashPreserver,
            ownsFilterSnapshot: ownsFilterSnapshot
        )

        await router.startBufferTimers()
        await instance.configure(finalConfiguration)

        if let configProvider {
            instance.startObserving(configProvider)
        }

        return instance
    }
}

// MARK: - Convenience

public extension TraceKitBuilder {
    /// 디버그용 기본 구성
    static func debug() -> TraceKitBuilder {
        TraceKitBuilder()
            .addConsole(formatter: PrettyTraceFormatter.verbose)
            .withConfiguration(.debug)
            .withPrivacyPolicy(.default)
            .applyLaunchArguments()
    }

    /// 프로덕션용 기본 구성
    @available(iOS 14.0, macOS 11.0, tvOS 14.0, watchOS 7.0, *)
    static func production() -> TraceKitBuilder {
        TraceKitBuilder()
            .addConsole(minLevel: .warning)
            .addOSLog(minLevel: .info)
            .addFile(minLevel: .info)
            .withConfiguration(.production)
            .withPrivacyPolicy(.default)
            .withCrashPreservation()
            .applyLaunchArguments()
    }
}
