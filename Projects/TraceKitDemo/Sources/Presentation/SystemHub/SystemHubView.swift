// SystemHubView.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import SwiftUI
import TraceKit

struct SystemHubView: View {
    @SwiftUI.Environment(\.traceContextID) private var contextID
    @StateObject private var runtimeModel = SystemRuntimeModel()
    @StateObject private var remoteConfigModel = RemoteConfigControlViewModel()
    @StateObject private var settingsModel = SettingsViewModel()
    @StateObject private var crashModel = CrashDemoViewModel()
    @State private var selection: SystemSection? = .runtime

    var body: some View {
        NavigationSplitView {
            List(SystemSection.allCases, selection: $selection) { section in
                NavigationLink(value: section) {
                    Label(section.title, systemImage: section.icon)
                }
            }
            .navigationTitle("시스템")
        } detail: {
            NavigationStack {
                switch selection {
                case .runtime:
                    RuntimeSettingsView(model: runtimeModel)
                case .remoteConfig:
                    RemoteConfigStatusView(model: remoteConfigModel)
                case .storage:
                    LogStorageView(model: settingsModel)
                case .crash:
                    CrashDangerZoneView(model: crashModel)
                case .diagnostics:
                    AdapterDiagnosticsView(
                        isFirebaseConfigured: TraceKitSetup.isFirebaseConfigured,
                        isMixpanelConfigured: TraceKitSetup.isMixpanelConfigured,
                        isRemoteConfigAvailable: remoteConfigModel.isRemoteConfigAvailable
                    )
                case nil:
                    ContentUnavailableView(
                        "시스템 항목을 선택하세요",
                        systemImage: "gearshape"
                    )
                }
            }
        }
        .trackScreen(
            "SystemHub",
            contextID: contextID,
            screenClass: "SystemHubView"
        )
    }
}

private enum SystemSection: String, CaseIterable, Identifiable {
    case runtime
    case remoteConfig
    case storage
    case crash
    case diagnostics

    var id: Self { self }

    var title: String {
        switch self {
        case .runtime: "Runtime"
        case .remoteConfig: "Remote Config"
        case .storage: "Storage"
        case .crash: "Crash Lab"
        case .diagnostics: "Adapters & Diagnostics"
        }
    }

    var icon: String {
        switch self {
        case .runtime: "slider.horizontal.3"
        case .remoteConfig: "cloud"
        case .storage: "externaldrive"
        case .crash: "exclamationmark.triangle"
        case .diagnostics: "stethoscope"
        }
    }
}

private struct RuntimeSettingsView: View {
    @ObservedObject var model: SystemRuntimeModel

    var body: some View {
        Form {
            Section {
                Picker("최소 로그 레벨", selection: $model.minimumLevel) {
                    ForEach(TraceLevel.allCases, id: \.self) { level in
                        Label(level.name, systemImage: level == .fatal ? "flame.fill" : "line.3.horizontal.decrease")
                            .tag(level)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SystemKeyValueRow("샘플링") {
                        Text(model.sampleRate, format: .percent.precision(.fractionLength(0)))
                    }
                    Slider(value: $model.sampleRate, in: 0 ... 1, step: 0.1)
                        .accessibilityLabel("샘플링 비율")
                }
            } header: {
                Text("필터")
            } footer: {
                Text("샘플링은 목적지 기본 정책에 적용됩니다.")
            }

            Section {
                Picker("전달 방식", selection: $model.bufferingMode) {
                    ForEach(SystemRuntimeModel.BufferingMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if model.bufferingMode == .bounded {
                    Stepper("최대 \(model.bufferCount)건", value: $model.bufferCount, in: 10 ... 500, step: 10)
                    Stepper(
                        "최대 \(model.flushInterval, format: .number.precision(.fractionLength(0)))초",
                        value: $model.flushInterval,
                        in: 1 ... 60,
                        step: 1
                    )
                }
            } header: {
                Text("로그 버퍼링")
            } footer: {
                Text("로그 채널에만 적용되며 에러·이벤트·스팬은 즉시 전달됩니다.")
            }

            Section {
                SystemStatusRow(title: "Sensitive Data Masking", value: "빌드 시 고정", icon: "lock.fill")
                SystemStatusRow(title: "Persistence 허용", value: "빌드 시 고정", icon: "lock.fill")
            } header: {
                Text("Privacy Boundary")
            } footer: {
                Text("Privacy 설정은 앱 초기 구성에서 고정되며 Runtime 또는 Remote Config로 완화할 수 없습니다.")
            }

            Section {
                Button {
                    Task { await model.apply() }
                } label: {
                    Label("Runtime 설정 적용", systemImage: "checkmark.circle")
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.applyState == .applying)

                Button {
                    Task { await model.flush() }
                } label: {
                    Label("지금 Flush", systemImage: "arrow.down.to.line.compact")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(model.flushState == .flushing)

                runtimeStatus
            }
        }
        .navigationTitle("Runtime")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private var runtimeStatus: some View {
        switch model.applyState {
        case .idle:
            EmptyView()
        case .applying:
            SystemStatusLabel(title: "설정 검증 및 적용 중", icon: "clock", tone: .neutral)
        case .dirty:
            SystemStatusLabel(title: "변경사항 미적용", icon: "pencil.circle", tone: .warning)
        case .applied:
            SystemStatusLabel(title: "TraceKit 런타임에 적용됨", icon: "checkmark.circle.fill", tone: .positive)
        case .rejected:
            SystemStatusLabel(
                title: "TraceKit이 설정을 거부함 · 이전 설정 유지",
                icon: "xmark.octagon.fill",
                tone: .negative
            )
        }

        if model.flushState == .flushing {
            SystemStatusLabel(title: "Flush 처리 중", icon: "clock", tone: .neutral)
        } else if model.flushState == .completed {
            SystemStatusLabel(
                title: "TraceKit flush 호출 완료 · 외부 벤더는 별도 확인",
                icon: "checkmark.circle",
                tone: .informational
            )
        }
    }
}

private struct RemoteConfigStatusView: View {
    @SwiftUI.Environment(\.traceContextID) private var contextID
    @ObservedObject var model: RemoteConfigControlViewModel

    var body: some View {
        Form {
            if model.currentConfig == nil {
                Section {
                    if let errorMessage = model.errorMessage {
                        SystemStatusLabel(
                            title: errorMessage,
                            icon: "exclamationmark.triangle.fill",
                            tone: .negative
                        )
                    } else {
                        ProgressView(model.isFetching ? "Firebase에서 가져오는 중" : "상태 확인 중")
                    }
                    Button("Fetch 다시 시도") {
                        Task { await model.fetchAndActivate() }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(model.isFetching)
                }
            } else if !model.isRemoteConfigAvailable {
                Section {
                    ContentUnavailableView(
                        "Remote Config 사용 불가",
                        systemImage: "icloud.slash",
                        description: Text(model.errorMessage ?? "Firebase 설정을 확인하세요.")
                    )
                }
            } else {
                Section("Fetch 상태") {
                    SystemStatusRow(
                        title: "최근 결과",
                        value: model.lastFetchStatus.displayText,
                        icon: model.lastFetchStatus.systemImage,
                        tone: model.lastFetchStatus.tone
                    )
                    SystemKeyValueRow("마지막 갱신") {
                        Text(model.lastFetchTimeDisplay)
                    }

                    if model.isFetching {
                        ProgressView("Firebase에서 가져오는 중")
                    }

                    if let errorMessage = model.errorMessage {
                        SystemStatusLabel(
                            title: errorMessage,
                            icon: "exclamationmark.triangle.fill",
                            tone: .negative
                        )
                    }
                }

                if let config = model.currentConfig {
                    Section {
                        SystemStatusRow(
                            title: "값 출처",
                            value: config.valueSource.displayText,
                            icon: config.valueSource.systemImage,
                            tone: config.valueSource.tone
                        )
                        SystemKeyValueRow("최소 레벨") {
                            Text(config.minLevel.name)
                        }
                        SystemKeyValueRow("샘플링") {
                            Text(config.samplingRatePercentage)
                        }
                        SystemBooleanRow(title: "Crashlytics", isEnabled: config.isCrashlyticsEnabled)
                        SystemBooleanRow(title: "Analytics", isEnabled: config.isAnalyticsEnabled)
                        SystemBooleanRow(title: "Performance", isEnabled: config.isPerformanceEnabled)
                    } header: {
                        Text("활성 Remote 값")
                    } footer: {
                        Text("Firebase에서 활성화된 값이며, TraceKit 유효성 검증 결과에 따라 실제 반영 여부와 다를 수 있습니다. 외부 벤더 수신 여부는 각 벤더 콘솔에서 확인해야 합니다.")
                    }

                    Section {
                        SystemKeyValueRow("Remote sanitizer 값") {
                            Text(config.isSanitizerEnabled ? "요청: 켜짐" : "요청: 꺼짐")
                        }
                        SystemStatusRow(title: "실제 Privacy Boundary", value: "빌드 시 고정", icon: "lock.fill")
                    } header: {
                        Text("Privacy")
                    } footer: {
                        Text("Remote sanitizer 값은 표시 전용이며 실제 마스킹을 끌 수 없습니다.")
                    }

                    Section {
                        SystemKeyValueRow("활성 variant") {
                            Text(config.demoExperimentVariant.displayName)
                        }
                        SystemKeyValueRow("CTA 문구") {
                            Text(config.demoExperimentVariant.callToActionTitle)
                        }

                        Button {
                            Task { await model.sendDemoExperiment(.exposure, contextID: contextID) }
                        } label: {
                            Label {
                                Text("노출 이벤트 전송")
                            } icon: {
                                Image(systemName: "eye")
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }

                        Button {
                            Task { await model.sendDemoExperiment(.conversion, contextID: contextID) }
                        } label: {
                            Label {
                                Text("전환 이벤트 전송")
                            } icon: {
                                Image(systemName: "checkmark.circle")
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }

                        if let action = model.lastExperimentAction {
                            SystemStatusLabel(
                                title: action.confirmationText,
                                icon: "clock.arrow.circlepath",
                                tone: .informational
                            )
                        }
                    } header: {
                        Text("A/B Test")
                    } footer: {
                        Text("Firebase Console에서 tracekit_demo_variant를 실험 parameter로 사용하고, 값을 바꾼 뒤 지금 Fetch하세요. 결과 수신은 Analytics DebugView에서 확인합니다.")
                    }
                }

                Section {
                    Button {
                        Task { await model.fetchAndActivate() }
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise")
                                .symbolRenderingMode(.monochrome)
                            Text("지금 Fetch")
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isFetching)
                    .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle("Remote Config")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CrashDangerZoneView: View {
    @ObservedObject var model: CrashDemoViewModel
    @State private var pendingCrash: CrashKind?
    @State private var showClearConfirmation = false
    @State private var showRecoveredLogs = false

    var body: some View {
        Form {
            Section("복구 상태") {
                Text(model.statusMessage)
                SystemKeyValueRow("기록된 로그") {
                    Text("\(model.recordedLogsCount)개")
                }
                SystemBooleanRow(title: "크래시 마커", isEnabled: model.crashMarkerDetected)
                SystemBooleanRow(title: "이전 크래시", isEnabled: model.hasPreviousCrash)

                Button {
                    Task { await model.updateStatus() }
                } label: {
                    Label("상태 새로고침", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }

                if model.hasPreviousCrash {
                    Button {
                        showRecoveredLogs = true
                    } label: {
                        Label("복구 로그 \(model.recoveredLogs.count)개 보기", systemImage: "doc.text.magnifyingglass")
                            .frame(minHeight: 44)
                    }
                }
            }

            Section {
                Button {
                    Task {
                        if model.isRecording {
                            model.stopRecording()
                        } else {
                            await model.startRecording()
                        }
                    }
                } label: {
                    Label(
                        model.isRecording ? "로그 기록 중지" : "로그 기록 시작",
                        systemImage: model.isRecording ? "stop.circle" : "record.circle"
                    )
                    .frame(minHeight: 44)
                }

                Button {
                    Task { await model.saveToFile() }
                } label: {
                    Label("복구 로그 파일 저장", systemImage: "square.and.arrow.down")
                        .frame(minHeight: 44)
                }
                .disabled(model.recordedLogsCount == 0)

                Button {
                    Task { await model.simulateCrash() }
                } label: {
                    Label("mmap 마커만 시뮬레이션", systemImage: "waveform.path.ecg")
                        .frame(minHeight: 44)
                }
            } header: {
                Text("기록 및 시뮬레이션")
            } footer: {
                Text("시뮬레이션은 앱을 종료하지 않습니다. 실제 크래시는 아래 Danger Zone에서만 실행됩니다.")
            }

            Section {
                ForEach(CrashKind.allCases) { crash in
                    Button(role: .destructive) {
                        pendingCrash = crash
                    } label: {
                        Label(crash.title, systemImage: crash.icon)
                            .frame(minHeight: 44)
                    }
                }
            } header: {
                Text("Danger Zone")
            } footer: {
                Text("확인 후 앱이 즉시 종료됩니다. 다시 실행해 복구 결과를 확인하세요.")
            }

            Section {
                Button(role: .destructive) {
                    showClearConfirmation = true
                } label: {
                    Label("복구 데이터 초기화", systemImage: "trash")
                        .frame(minHeight: 44)
                }
            }
        }
        .navigationTitle("Crash Lab")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.checkPreviousCrash() }
        .onDisappear { model.stopRecording() }
        .sheet(isPresented: $showRecoveredLogs) {
            SystemLogListSheet(title: "복구된 로그", logs: model.recoveredLogs)
        }
        .confirmationDialog(
            "실제 크래시를 실행할까요?",
            isPresented: crashDialogPresented,
            titleVisibility: .visible,
            presenting: pendingCrash
        ) { crash in
            Button("\(crash.title) 실행", role: .destructive) {
                pendingCrash = nil
                Task { await run(crash) }
            }
            Button("취소", role: .cancel) {
                pendingCrash = nil
            }
        } message: { crash in
            Text("\(crash.detail) 앱이 종료되며 저장하지 않은 작업은 사라집니다.")
        }
        .confirmationDialog(
            "복구 데이터를 초기화할까요?",
            isPresented: $showClearConfirmation,
            titleVisibility: .visible
        ) {
            Button("초기화", role: .destructive) {
                Task {
                    await model.clearLogs()
                    model.clearMmapData()
                }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("기록된 로그와 mmap 크래시 마커를 삭제합니다.")
        }
    }

    private var crashDialogPresented: Binding<Bool> {
        Binding(
            get: { pendingCrash != nil },
            set: { if !$0 { pendingCrash = nil } }
        )
    }

    private func run(_ crash: CrashKind) async {
        switch crash {
        case .fatalError: await model.triggerRealCrash()
        case .exception: await model.triggerNSExceptionCrash()
        case .forceUnwrap: await model.triggerForceUnwrapCrash()
        case .arrayIndex: await model.triggerArrayCrash()
        }
    }
}

private enum CrashKind: String, CaseIterable, Identifiable {
    case fatalError
    case exception
    case forceUnwrap
    case arrayIndex

    var id: Self { self }

    var title: String {
        switch self {
        case .fatalError: "fatalError"
        case .exception: "NSException"
        case .forceUnwrap: "Force Unwrap"
        case .arrayIndex: "Array Index"
        }
    }

    var detail: String {
        switch self {
        case .fatalError: "Swift fatalError를 발생시킵니다."
        case .exception: "Objective-C NSException을 발생시킵니다."
        case .forceUnwrap: "nil Optional을 강제 언래핑합니다."
        case .arrayIndex: "빈 배열의 인덱스에 접근합니다."
        }
    }

    var icon: String {
        switch self {
        case .fatalError: "bolt.trianglebadge.exclamationmark"
        case .exception: "exclamationmark.bubble"
        case .forceUnwrap: "questionmark.app.dashed"
        case .arrayIndex: "square.stack.3d.up.slash"
        }
    }
}

private struct AdapterDiagnosticsView: View {
    let isFirebaseConfigured: Bool
    let isMixpanelConfigured: Bool
    let isRemoteConfigAvailable: Bool

    var body: some View {
        Form {
            Section("로컬 로그 Destination") {
                SystemStatusRow(
                    title: "OSLog",
                    value: "초기 구성에 등록",
                    icon: "checkmark.circle.fill",
                    tone: .positive
                )
                SystemStatusRow(
                    title: "File",
                    value: "초기 구성에 등록",
                    icon: "checkmark.circle.fill",
                    tone: .positive
                )
                SystemStatusRow(
                    title: "In-memory",
                    value: "초기 구성에 등록",
                    icon: "checkmark.circle.fill",
                    tone: .positive
                )
            }

            Section {
                SystemStatusRow(title: "Crashlytics", value: firebaseStatus, icon: firebaseIcon, tone: firebaseTone)
                SystemStatusRow(title: "Analytics", value: firebaseStatus, icon: firebaseIcon, tone: firebaseTone)
                SystemStatusRow(title: "Performance", value: firebaseStatus, icon: firebaseIcon, tone: firebaseTone)
                SystemStatusRow(
                    title: "Remote Config",
                    value: isRemoteConfigAvailable ? "사용 가능" : "사용 불가",
                    icon: isRemoteConfigAvailable ? "checkmark.circle.fill" : "minus.circle",
                    tone: isRemoteConfigAvailable ? .positive : .neutral
                )
            } header: {
                Text("Firebase Adapters")
            } footer: {
                Text("등록 상태는 앱 초기 구성 기준입니다. 이벤트 수신 여부는 Firebase 콘솔에서 별도 확인하세요.")
            }

            Section {
                SystemStatusRow(title: "구성", value: sentryStatus, icon: sentryIcon, tone: sentryTone)
            } header: {
                Text("Sentry")
            } footer: {
                Text("설정 파일 감지는 SDK 초기화 또는 이벤트 수신 완료를 의미하지 않습니다.")
            }

            Section {
                SystemStatusRow(
                    title: "Analytics",
                    value: isMixpanelConfigured ? "Adapter 등록됨 · 수신 미확인" : "미등록 · 설정 없음",
                    icon: isMixpanelConfigured ? "checkmark.circle.fill" : "minus.circle",
                    tone: isMixpanelConfigured ? .informational : .neutral
                )
            } header: {
                Text("Mixpanel")
            } footer: {
                Text("TraceKit 수동 이벤트만 전달하며 자동 이벤트 수집은 비활성화합니다.")
            }

            Section {
                SystemStatusRow(
                    title: "MetricKit Source",
                    value: "앱 시작 시 구독 요청",
                    icon: "waveform.path.ecg",
                    tone: .informational
                )
                SystemStatusRow(
                    title: "Diagnostic Destination",
                    value: "미등록 · 중복 보고 방지",
                    icon: "arrow.triangle.branch",
                    tone: .neutral
                )
            } header: {
                Text("Diagnostics")
            } footer: {
                Text("MetricKit은 OS 진단 입력 source입니다. 벤더 SDK의 자동 수집과 중복되지 않도록 별도 destination을 등록하지 않습니다.")
            }
        }
        .navigationTitle("Adapters & Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var firebaseStatus: String {
        isFirebaseConfigured
            ? "Adapter 등록됨 · 수신 미확인"
            : "미등록 · Firebase 설정 없음"
    }

    private var firebaseIcon: String {
        isFirebaseConfigured ? "checkmark.circle.fill" : "minus.circle"
    }

    private var firebaseTone: SystemStatusTone {
        isFirebaseConfigured ? .informational : .neutral
    }

    private var sentryStatus: String {
        #if canImport(Sentry)
            Bundle.main.url(forResource: "Sentry", withExtension: "plist") == nil
                ? "비활성 · 설정 파일 없음"
                : "설정 파일 감지"
        #else
            "SDK 미포함"
        #endif
    }

    private var sentryIcon: String {
        sentryStatus == "설정 파일 감지" ? "checkmark.seal.fill" : "minus.circle"
    }

    private var sentryTone: SystemStatusTone {
        sentryStatus == "설정 파일 감지" ? .informational : .neutral
    }
}

private struct SystemStatusLabel: View {
    let title: String
    let icon: String
    let tone: SystemStatusTone

    var body: some View {
        Label {
            Text(title)
                .foregroundStyle(.primary)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(tone.color)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SystemStatusRow: View {
    let title: String
    let value: String
    let icon: String
    let tone: SystemStatusTone

    init(
        title: String,
        value: String,
        icon: String,
        tone: SystemStatusTone = .neutral
    ) {
        self.title = title
        self.value = value
        self.icon = icon
        self.tone = tone
    }

    var body: some View {
        SystemKeyValueRow(title) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(tone.color)
                Text(value)
                    .foregroundStyle(.primary)
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
    }
}

private enum SystemStatusTone {
    case neutral
    case informational
    case positive
    case warning
    case negative

    var color: Color {
        switch self {
        case .neutral: Theme.Colors.textSecondary
        case .informational: Theme.Colors.information
        case .positive: Theme.Colors.success
        case .warning: Theme.Colors.warning
        case .negative: Theme.Colors.error
        }
    }
}

private extension RemoteConfigControlViewModel.FetchStatus {
    var tone: SystemStatusTone {
        switch self {
        case .notFetched: .neutral
        case .fetching, .realtimeUpdate: .informational
        case .success: .positive
        case .throttled: .warning
        case .failed: .negative
        }
    }
}

private extension RemoteConfigValueSource {
    var tone: SystemStatusTone {
        switch self {
        case .remote: .informational
        case .defaultValue: .warning
        case .staticValue: .neutral
        case .mixed: .warning
        }
    }
}

struct SystemKeyValueRow<Value: View>: View {
    @SwiftUI.Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let title: String
    let value: Value

    init(_ title: String, @ViewBuilder value: () -> Value) {
        self.title = title
        self.value = value()
    }

    @ViewBuilder
    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.body)
                value
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: 12)
                value
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct SystemBooleanRow: View {
    let title: String
    let isEnabled: Bool

    var body: some View {
        SystemStatusRow(
            title: title,
            value: isEnabled ? "켜짐" : "꺼짐",
            icon: isEnabled ? "checkmark.circle.fill" : "xmark.circle",
            tone: isEnabled ? .positive : .neutral
        )
    }
}

private struct SystemLogListSheet: View {
    let title: String
    let logs: [TraceMessage]
    @SwiftUI.Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if logs.isEmpty {
                    ContentUnavailableView(
                        "표시할 로그 없음",
                        systemImage: "doc.text.magnifyingglass"
                    )
                } else {
                    List(logs) { log in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(log.level.name)
                                    .font(.caption.weight(.semibold))
                                Text(log.timestamp, style: .time)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(log.message)
                                .font(.body)
                            Text("\(log.category) · \(log.fileName):\(log.line)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
        }
    }
}
