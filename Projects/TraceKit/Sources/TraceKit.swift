// TraceKit.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.

import Foundation

/// 시멘틱 계측 파사드
///
/// 로그·에러·이벤트·화면·사용자 컨텍스트·성능 스팬·OS 진단을 각각의 의미를 보존한 채
/// ``TraceRouter``로 넘깁니다. 모든 외부 전송·디스크 저장 앞에는 불변
/// ``TracePrivacyBoundary``가 놓입니다.
///
/// ## 사용 표면은 정적 async API 하나
/// ```swift
/// await TraceKit.info("주문 생성", category: "Order", metadata: ["item_count": .int(3)])
/// await TraceKit.record(error, severity: .error, category: "Payment", contextID: contextID)
/// await TraceKit.track("purchase_completed", contextID: contextID, properties: ["amount": .int(9900)])
/// let receipt = await TraceKit.measure(name: "checkout") { await service.checkout() }
/// ```
/// 동기 문맥의 fire-and-forget이 필요하면 호출부가 `Task { await ... }`를 소유합니다.
/// 별도 표면(`TraceKit.async`, 정적 fire-and-forget 오버로드)은 두지 않습니다.
@TraceKitActor
public final class TraceKit {
    // MARK: - Shared

    private static var _shared: TraceKit?

    /// `buildAsShared()` 이전 호출을 보관하는 버퍼 (H-3)
    private static let pendingBuffer = PendingSignalBuffer()

    /// 공유 인스턴스가 구성되었는지
    public static var isConfigured: Bool { _shared != nil }

    /// 공유 인스턴스 설정 후 대기 중이던 호출을 순서대로 재생한다.
    static func setShared(_ instance: TraceKit) async {
        _shared = instance
        await instance.replayPendingOperations()
    }

    /// 정적 API가 사용하는 현재 공유 인스턴스
    static func sharedInstance() -> TraceKit? { _shared }

    /// 공유 인스턴스가 없을 때 호출을 보관한다.
    static func bufferUntilConfigured(_ operation: PendingSignalBuffer.Operation) async {
        await pendingBuffer.append(operation)
    }

    /// 공유 인스턴스 해제 — 테스트 격리용
    static func resetShared() async {
        let previous = _shared
        _shared = nil
        _ = await pendingBuffer.drain()
        TraceFilterSnapshot.shared.reset()
        await previous?.shutdown()
    }

    // MARK: - Properties

    private let router: TraceRouter

    /// 불변 개인정보 경계 — 프로세스 수명 동안 바뀌지 않는다.
    public nonisolated let privacyBoundary: TracePrivacyBoundary

    private var configuration: TraceRuntimeConfiguration

    private let screenContexts = ScreenContextStore()

    private var contextProvider: (any UserContextProvider)?

    private var crashPreserver: CrashTracePreserver?

    private var userContext: UserContext?

    private var userContextMutationGeneration: UInt64 = 0

    private var hasExplicitlyLoggedOut = false

    private var configurationTask: Task<Void, Never>?

    /// 이 인스턴스가 공유 인스턴스인지 — 필터 스냅샷 갱신 여부를 가른다.
    private var ownsFilterSnapshot: Bool

    // MARK: - Init

    init(
        router: TraceRouter,
        privacyPolicy: TracePrivacyPolicy,
        configuration: TraceRuntimeConfiguration,
        contextProvider: (any UserContextProvider)? = nil,
        crashPreserver: CrashTracePreserver? = nil,
        ownsFilterSnapshot: Bool = false
    ) {
        self.router = router
        privacyBoundary = TracePrivacyBoundary(policy: privacyPolicy)
        self.configuration = configuration
        self.contextProvider = contextProvider
        self.crashPreserver = crashPreserver
        self.ownsFilterSnapshot = ownsFilterSnapshot
    }

    deinit {
        configurationTask?.cancel()
    }

    // MARK: - 로깅

    /// 로그 1건을 파이프라인에 넣는다.
    ///
    /// `message`는 레벨·카테고리 필터를 통과한 뒤에만 평가됩니다.
    public func log(
        level: TraceLevel,
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        guard passesFilter(level: level, category: category) else { return }

        let traceMessage = TraceMessage(
            level: level,
            message: message(),
            category: category,
            contextID: contextID,
            metadata: metadata,
            file: file,
            function: function,
            line: line
        )
        await submit(traceMessage)
    }

    /// 이미 만들어진 메시지를 파이프라인에 넣는다 (pending replay 경로).
    func submit(_ message: TraceMessage) async {
        guard passesFilter(level: message.level, category: message.category) else { return }

        var enriched = message
        if let context = await resolveUserContext() {
            enriched = enriched.withUserContext(context)
        }

        let sanitized = privacyBoundary.sanitize(enriched)

        if privacyBoundary.allowsPersistence, let crashPreserver {
            await crashPreserver.record(sanitized)
        }

        await router.dispatch(.log(sanitized))
    }

    public func verbose(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .verbose, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    public func debug(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .debug, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    public func info(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .info, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    public func warning(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .warning, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    public func error(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .error, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    public func fatal(
        _ message: @autoclosure @Sendable () -> String,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue]? = nil,
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        await log(
            level: .fatal, message(), category: category, contextID: contextID,
            metadata: metadata, file: file, function: function, line: line
        )
    }

    // MARK: - 에러

    /// 에러를 타입 그대로 에러 채널에 기록한다.
    ///
    /// - Important: 스택은 이 호출 지점 기준입니다. throw-site 스택이 필요하면
    ///   오류 생성 시점에 stack snapshot을 `metadata`로 직접 담으세요.
    public func record(
        _ error: any Error,
        severity: TraceLevel = .error,
        category: String = "Default",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        let traceError = TraceError(
            error: error,
            severity: severity,
            category: category,
            contextID: contextID,
            metadata: await enriched(metadata, contextID: contextID),
            file: file,
            function: function,
            line: line
        )
        await dispatch(.error(traceError))
    }

    // MARK: - 분석 이벤트

    /// 분석 이벤트를 기록한다. 같은 scene의 현재 화면이 `screen` 키로 자동 주입된다.
    public func track(
        _ name: String,
        contextID: TraceContextID? = nil,
        properties: [String: TraceMetadataValue] = [:]
    ) async {
        let event = TraceEvent(
            name: name,
            contextID: contextID,
            properties: await enriched(properties, contextID: contextID)
        )
        await dispatch(.event(event))
    }

    /// 화면 진입을 기록한다.
    ///
    /// 같은 `contextID` 범위에서 직전 화면을 계산해 첨부하고,
    /// 이후 이벤트·에러에 `screen` 값을 자동 주입할 수 있도록 현재 화면을 갱신합니다.
    /// breadcrumb용 로그도 함께 남기므로 벤더 자동 화면 수집을 꺼도 크래시 타임라인이 유지됩니다.
    public func trackScreen(
        _ name: String,
        contextID: TraceContextID? = nil,
        screenClass: String? = nil,
        isSensitive: Bool = false,
        properties: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        let previousScreen = await screenContexts.setCurrentScreen(name, for: contextID)

        let screen = TraceScreenView(
            contextID: contextID,
            name: name,
            screenClass: screenClass,
            previousScreen: previousScreen,
            isSensitive: isSensitive,
            properties: properties
        )
        await dispatch(.screenView(screen))

        await log(
            level: .info,
            "화면 진입: \(name)",
            category: "Screen",
            contextID: contextID,
            file: file,
            function: function,
            line: line
        )
    }

    // MARK: - 사용자 컨텍스트

    /// 사용자 컨텍스트를 변경하고 user-context 채널에 1회 동기화한다.
    ///
    /// 컨텍스트 변경은 이벤트입니다. 로그 1건마다 벤더 SDK에 재설정하지 않습니다(M-3).
    ///
    /// - `id`가 nil이고 `attributes`가 비면 **로그아웃** — nil을 전파하고 로컬 userId도 지웁니다.
    /// - `id`가 nil이고 `attributes`가 있으면 **속성만 갱신** — 기존 userId를 유지합니다.
    ///   userId를 지우면서 속성을 남기려면 로그아웃 후 다시 호출하세요.
    /// - `id`가 기존 userId와 다르면 **계정 전환** — 이전 사용자의 속성을 지운 뒤 새 속성을 적용합니다.
    public func setUser(
        id: String?,
        attributes: [String: TraceMetadataValue] = [:]
    ) async {
        userContextMutationGeneration &+= 1
        let mutationGeneration = userContextMutationGeneration

        if id == nil, attributes.isEmpty {
            // 로그아웃 — provider가 자체 userId 상태를 들고 있어도 로컬 컨텍스트에서는 지운다.
            // userId 진실 공급원이 이원화되는 것을 막는다.
            var context = await contextProvider?.currentContext()
            guard mutationGeneration == userContextMutationGeneration else { return }
            context?.userId = nil
            userContext = context
            hasExplicitlyLoggedOut = true
            await dispatch(.userContext(nil))
            return
        }

        var context = await resolveUserContext() ?? .minimal()
        guard mutationGeneration == userContextMutationGeneration else { return }
        if let id {
            if context.userId != id {
                context.customAttributes = [:]
            }
            context.userId = id
        }
        context.customAttributes.merge(attributes) { _, updated in updated }
        userContext = context
        hasExplicitlyLoggedOut = false

        await dispatch(.userContext(context))
    }

    /// 현재 사용자 컨텍스트 (정제 전 원본)
    public var currentUserContext: UserContext? { userContext }

    // MARK: - 화면 컨텍스트 수명주기

    /// scene 종료 시 해당 화면 컨텍스트를 정리한다.
    ///
    /// `UIScene.didDisconnectNotification` 등 scene 해제 시점에 호출하지 않으면
    /// 장기 실행 multi-window 사용에서 컨텍스트 저장소가 무한 성장합니다.
    /// 레퍼런스 배선은 데모의 `ScreenTracking+SwiftUI.swift` 참조.
    public func removeScreenContext(for contextID: TraceContextID) async {
        await screenContexts.removeContext(contextID)
    }

    // MARK: - 성능 스팬

    /// 블록 실행 시간을 스팬 lifecycle로 측정한다.
    ///
    /// 어댑터는 `spanStarted`에서 벤더 native handle을 열고 `spanEnded`에서 닫습니다.
    /// 성공·throw·취소 모든 경로에서 종료가 정확히 한 번 전달됩니다.
    @discardableResult
    public func measure<T: Sendable>(
        name: String,
        category: String = "Performance",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line,
        operation: @Sendable () async throws -> T
    ) async rethrows -> T {
        let started = TraceSpanStarted(
            name: name,
            category: category,
            contextID: contextID,
            metadata: metadata
        )
        await dispatch(.spanStarted(started))

        do {
            let result = try await operation()
            await endSpan(started, status: .success, file: file, function: function, line: line)
            return result
        } catch {
            let status: TraceSpanStatus =
                (error is CancellationError || Task.isCancelled) ? .cancelled : .failure
            await endSpan(
                started,
                status: status,
                extra: ["error": .string(String(describing: type(of: error)))],
                file: file,
                function: function,
                line: line
            )
            throw error
        }
    }

    /// 수동 스팬 시작 — `measure`로 감쌀 수 없는 경계에서 사용한다.
    public func startSpan(
        name: String,
        category: String = "Performance",
        contextID: TraceContextID? = nil,
        metadata: [String: TraceMetadataValue] = [:]
    ) async -> TraceSpanStarted {
        let started = TraceSpanStarted(
            name: name,
            category: category,
            contextID: contextID,
            metadata: metadata
        )
        await dispatch(.spanStarted(started))
        return started
    }

    /// 수동 스팬 종료
    public func endSpan(
        _ started: TraceSpanStarted,
        status: TraceSpanStatus = .success,
        extra: [String: TraceMetadataValue] = [:],
        file: String = #fileID,
        function: String = #function,
        line: Int = #line
    ) async {
        let ended = TraceSpanEnded(id: started.id, status: status, metadata: extra)
        await dispatch(.spanEnded(ended))

        // 로컬 가시성용 breadcrumb. 어댑터는 이 문자열을 파싱하지 않는다 —
        // 성능 데이터는 spanStarted/spanEnded 구조체로만 전달된다(C-3).
        let durationMs = Double(
            ended.monotonicEndNanoseconds &- started.monotonicStartNanoseconds
        ) / 1_000_000

        await log(
            level: .debug,
            "▶ [\(started.name)] completed in \(String(format: "%.2f", durationMs))ms",
            category: started.category,
            contextID: started.contextID,
            metadata: [
                "span_id": .string(started.id.uuidString),
                "span_name": .string(started.name),
                "duration_ms": .double(durationMs),
                "status": .string(status.rawValue),
            ],
            file: file,
            function: function,
            line: line
        )
    }

    // MARK: - OS 진단

    /// MetricKit 등 진단 source가 정규화한 payload를 진단 채널로 보낸다.
    public func record(_ diagnostic: TraceDiagnostic) async {
        await dispatch(.diagnostic(diagnostic))
    }

    // MARK: - 설정

    /// 런타임 설정을 검증 후 적용한다.
    ///
    /// 검증에 실패하면 마지막 정상 설정을 유지하고 로컬 진단 로그만 남깁니다.
    @discardableResult
    public func configure(_ candidate: TraceRuntimeConfiguration) async -> Bool {
        let registered = await router.registeredIdentifiers

        switch candidate.validated(againstRegistered: registered) {
        case let .success(normalized):
            let previouslyEnabled = configuration.enabledDestinationIDs ?? registered
            let newlyEnabled = normalized.enabledDestinationIDs ?? registered
            let reenabledIdentifiers = newlyEnabled.subtracting(previouslyEnabled)
            let sanitizedContext: UserContext?
            if reenabledIdentifiers.isEmpty {
                sanitizedContext = nil
            } else {
                let currentContext = await resolveUserContext()
                sanitizedContext = hasExplicitlyLoggedOut
                    ? nil
                    : currentContext.map(privacyBoundary.sanitize)
            }

            configuration = normalized
            if ownsFilterSnapshot {
                TraceFilterSnapshot.shared.update(
                    minimumLevel: normalized.minimumLevel,
                    enabledCategories: normalized.enabledCategories
                )
            }
            if reenabledIdentifiers.isEmpty {
                await router.apply(normalized)
            } else {
                await router.apply(
                    normalized,
                    synchronizingUserContext: sanitizedContext
                )
            }
            return true

        case let .failure(error):
            await log(
                level: .warning,
                "런타임 설정을 적용하지 않았습니다: \(error)",
                category: "Configuration",
                metadata: ["reason": .string(String(describing: error))]
            )
            return false
        }
    }

    /// 현재 적용 중인 런타임 설정
    public var runtimeConfiguration: TraceRuntimeConfiguration { configuration }

    /// provider 스트림을 구독해 설정 변경을 반영한다.
    func startObserving(_ provider: any TraceConfigProvider) {
        configurationTask?.cancel()
        configurationTask = Task { [weak self] in
            let stream = await provider.configurations()
            for await candidate in stream {
                guard let self else { return }
                await self.configure(candidate)
            }
        }
    }

    // MARK: - 크래시 복구

    /// 크래시 시그널 핸들러 설치 (명시적 옵트인)
    public func installSignalHandlers() async {
        await crashPreserver?.installSignalHandlers()
    }

    /// 직전 실행에서 보존된 로그 복구
    public func recoverCrashLogs() async -> [TraceMessage]? {
        guard let crashPreserver else { return nil }
        return try? await crashPreserver.recover()
    }

    /// 보존된 크래시 로그 삭제
    public func clearCrashLogs() async {
        try? await crashPreserver?.clear()
    }

    // MARK: - Flush / Shutdown

    /// 버퍼된 로그를 내보내고 모든 전달이 끝날 때까지 기다린다.
    public func flush() async {
        await router.flushAll()
    }

    /// 타이머·구독을 정리하고 남은 데이터를 내보낸다.
    public func shutdown() async {
        configurationTask?.cancel()
        configurationTask = nil
        await router.shutdown()
    }

    // MARK: - Private

    private func passesFilter(level: TraceLevel, category: String) -> Bool {
        guard level >= configuration.minimumLevel else { return false }
        guard let enabledCategories = configuration.enabledCategories else { return true }
        return enabledCategories.contains(category)
    }

    private func dispatch(_ signal: TraceSignal) async {
        guard let sanitized = privacyBoundary.sanitize(signal) else { return }
        await router.dispatch(sanitized)
    }

    /// 같은 scene의 현재 화면을 `screen` 키로 주입한다.
    ///
    /// 호출부가 직접 넣은 `screen` 값이 있으면 그것을 우선합니다.
    private func enriched(
        _ properties: [String: TraceMetadataValue],
        contextID: TraceContextID?
    ) async -> [String: TraceMetadataValue] {
        guard properties["screen"] == nil,
              let screen = await screenContexts.currentScreen(for: contextID)
        else { return properties }

        var result = properties
        result["screen"] = .string(screen)
        return result
    }

    private func resolveUserContext() async -> UserContext? {
        if let userContext { return userContext }
        guard let contextProvider else { return nil }

        let context = await contextProvider.currentContext()
        if let userContext { return userContext }
        userContext = context
        return context
    }

    private func replayPendingOperations() async {
        let (operations, droppedCount) = await Self.pendingBuffer.drain()
        guard !operations.isEmpty || droppedCount > 0 else { return }

        if droppedCount > 0 {
            await log(
                level: .warning,
                "초기화 전 대기 버퍼 상한 초과로 \(droppedCount)건을 버렸습니다",
                category: "TraceKit",
                metadata: ["dropped_count": .int(droppedCount)]
            )
        }

        for operation in operations {
            switch operation {
            case let .log(message):
                await submit(message)
            case let .error(traceError):
                await dispatch(.error(traceError))
            case let .event(name, contextID, properties):
                await track(name, contextID: contextID, properties: properties)
            case let .screenView(name, contextID, screenClass, isSensitive, properties):
                await trackScreen(
                    name,
                    contextID: contextID,
                    screenClass: screenClass,
                    isSensitive: isSensitive,
                    properties: properties
                )
            case let .userContext(id, attributes):
                await setUser(id: id, attributes: attributes)
            case let .diagnostic(diagnostic):
                await record(diagnostic)
            }
        }
    }
}
