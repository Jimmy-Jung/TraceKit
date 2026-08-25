// LiveTimelineView.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import SwiftUI
import TraceKit

@MainActor
struct LiveTimelineView: View {
    @SwiftUI.Environment(\.traceContextID) private var contextID
    @SwiftUI.Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var stream: TraceStream

    @State private var filter = TimelineFilter()
    @State private var isAutoScrollEnabled = true
    @State private var isClearConfirmationPresented = false

    init() {
        stream = .shared
    }

    init(stream: TraceStream) {
        self.stream = stream
    }

    private var filteredRecords: [TraceTimelineItem] {
        filter.apply(to: stream.records)
    }

    private var searchText: Binding<String> {
        Binding(
            get: { filter.query },
            set: { filter = filter.searching($0) }
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusHeader
                filterBar
                Divider()
                timelineContent
            }
            .background(Theme.Colors.background)
            .navigationTitle("라이브 타임라인")
            .navigationDestination(for: UUID.self) { recordID in
                if let item = stream.records.first(where: { $0.id == recordID }) {
                    TimelineSignalDetailView(item: item)
                } else {
                    ContentUnavailableView(
                        "signal을 찾을 수 없습니다",
                        systemImage: "waveform.slash",
                        description: Text("보관 한도를 초과했거나 타임라인이 초기화되었습니다.")
                    )
                }
            }
            .searchable(
                text: searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "제목, category, context, metadata 검색"
            )
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        isAutoScrollEnabled.toggle()
                    } label: {
                        Label(
                            "자동 스크롤",
                            systemImage: isAutoScrollEnabled
                                ? "arrow.down.to.line.circle.fill"
                                : "arrow.down.to.line.circle"
                        )
                        .labelStyle(.iconOnly)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("자동 스크롤")
                    .accessibilityValue(isAutoScrollEnabled ? "켜짐" : "꺼짐")

                    Button(role: .destructive) {
                        isClearConfirmationPresented = true
                    } label: {
                        Label("타임라인 비우기", systemImage: "trash")
                            .labelStyle(.iconOnly)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(stream.records.isEmpty)
                    .accessibilityLabel("타임라인 비우기")
                }
            }
            .confirmationDialog(
                "타임라인을 비울까요?",
                isPresented: $isClearConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button("모두 지우기", role: .destructive) {
                    stream.clear()
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("메모리에 저장된 로컬 signal \(stream.records.count)건이 삭제됩니다.")
            }
        }
        .trackScreen(
            "LiveTimeline",
            contextID: contextID,
            screenClass: "LiveTimelineView"
        )
    }

    private var statusHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.Colors.success)
                .accessibilityHidden(true)

            Text("TraceKit 로컬 destination 수신")
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textPrimary)

            Spacer(minLength: Theme.Spacing.sm)

            Text("\(filteredRecords.count) / \(stream.records.count)건")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("TraceKit 로컬 destination 수신")
        .accessibilityValue("전체 \(stream.records.count)건 중 \(filteredRecords.count)건 표시")
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                channelMenu
                kindMenu

                if filter.isActive {
                    Button {
                        filter = filter.resetting()
                    } label: {
                        Label("필터 초기화", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityHint("검색어와 모든 필터를 초기화합니다")
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
        }
        .padding(.vertical, Theme.Spacing.xs)
    }

    private var channelMenu: some View {
        Menu {
            Button("전체 Channel") {
                filter = filter.selecting(channel: nil)
            }

            Divider()

            ForEach(TraceChannel.allCases, id: \.self) { channel in
                Button {
                    filter = filter.selecting(channel: channel)
                } label: {
                    if filter.channel == channel {
                        Label(channel.timelineTitle, systemImage: "checkmark")
                    } else {
                        Text(channel.timelineTitle)
                    }
                }
            }
        } label: {
            Label(
                filter.channel?.timelineTitle ?? "전체 Channel",
                systemImage: "point.3.connected.trianglepath.dotted"
            )
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .accessibilityLabel("Channel 필터")
        .accessibilityValue(filter.channel?.timelineTitle ?? "전체")
    }

    private var kindMenu: some View {
        Menu {
            Button("전체 종류") {
                filter = filter.selecting(kind: nil)
            }

            Divider()

            ForEach(TraceTimelineItem.Kind.allCases) { kind in
                Button {
                    filter = filter.selecting(kind: kind)
                } label: {
                    if filter.kind == kind {
                        Label(kind.timelineTitle, systemImage: "checkmark")
                    } else {
                        Text(kind.timelineTitle)
                    }
                }
            }
        } label: {
            Label(
                filter.kind?.timelineTitle ?? "전체 종류",
                systemImage: "line.3.horizontal.decrease"
            )
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .accessibilityLabel("signal 종류 필터")
        .accessibilityValue(filter.kind?.timelineTitle ?? "전체")
    }

    @ViewBuilder
    private var timelineContent: some View {
        if stream.records.isEmpty {
            ContentUnavailableView(
                "아직 수신된 signal이 없습니다",
                systemImage: "waveform.path.ecg",
                description: Text("기능 실험실 또는 시나리오에서 기능을 실행하면 여기에 표시됩니다.")
            )
        } else if filteredRecords.isEmpty {
            ContentUnavailableView {
                Label("조건에 맞는 signal이 없습니다", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("검색어 또는 Channel·종류 필터를 변경해 보세요.")
            } actions: {
                Button("필터 초기화") {
                    filter = filter.resetting()
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
            }
        } else {
            timelineList
        }
    }

    private var timelineList: some View {
        ScrollViewReader { proxy in
            List(filteredRecords) { item in
                NavigationLink(value: item.id) {
                    TimelineSignalRow(item: item)
                }
                .id(item.id)
                .listRowBackground(Theme.Colors.background)
            }
            .listStyle(.plain)
            .onChange(of: stream.records.last?.id) { _, newID in
                guard isAutoScrollEnabled,
                      let newID,
                      filteredRecords.contains(where: { $0.id == newID })
                else {
                    return
                }

                if reduceMotion {
                    proxy.scrollTo(newID, anchor: .bottom)
                } else {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(newID, anchor: .bottom)
                    }
                }
            }
        }
    }
}

private struct TimelineSignalRow: View {
    let item: TraceTimelineItem

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: item.kind.timelineSystemImage)
                .font(.title3)
                .foregroundStyle(item.timelineTint)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                    Text(item.kind.timelineTitle)
                        .font(Theme.Typography.caption.weight(.semibold))
                        .foregroundStyle(Theme.Colors.textPrimary)

                    Text(item.category)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)

                    Spacer(minLength: Theme.Spacing.xs)

                    Text(item.timestamp, format: .dateTime.hour().minute().second())
                        .font(Theme.Typography.monoSmall)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .monospacedDigit()
                }

                Text(item.title)
                    .font(Theme.Typography.headline)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if let detail = item.detail, detail != item.title {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(2)
                }

                if let contextID = item.contextID {
                    Label(contextID, systemImage: "link")
                        .font(Theme.Typography.monoSmall)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.kind.timelineTitle), \(item.title)")
        .accessibilityValue(item.accessibilitySummary)
        .accessibilityHint("두 번 탭하여 signal 상세 정보를 봅니다")
    }
}

private struct TimelineSignalDetailView: View {
    let item: TraceTimelineItem

    var body: some View {
        List {
            Section("수신 상태") {
                Label {
                    Text("TraceKit 로컬 destination 수신")
                        .foregroundStyle(Theme.Colors.textPrimary)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Theme.Colors.success)
                }
                TimelineDetailRow(
                    label: "로컬 수신 시각",
                    value: item.receivedAt.formatted(date: .abbreviated, time: .standard)
                )
            }

            Section("Signal") {
                TimelineDetailRow(label: "종류", value: item.kind.timelineTitle)
                TimelineDetailRow(label: "Channel", value: item.channel.timelineTitle)
                TimelineDetailRow(label: "제목", value: item.title)
                TimelineDetailRow(label: "Category", value: item.category)

                if let detail = item.detail {
                    TimelineDetailRow(label: "내용", value: detail)
                }
                if let level = item.level {
                    TimelineDetailRow(label: "Level", value: level.name)
                }

                TimelineDetailRow(
                    label: "발생 시각",
                    value: item.timestamp.formatted(date: .abbreviated, time: .standard)
                )
            }

            Section("Context / Correlation") {
                TimelineDetailRow(label: "Signal ID", value: item.id.uuidString, isMonospaced: true)

                if let contextID = item.contextID {
                    TimelineDetailRow(label: "Context ID", value: contextID, isMonospaced: true)
                } else {
                    TimelineDetailRow(label: "Context ID", value: "없음")
                }

                ForEach(correlationFields, id: \.label) { field in
                    TimelineDetailRow(label: field.label, value: field.value, isMonospaced: true)
                }
            }

            Section("Signal 상세") {
                ForEach(signalFields, id: \.label) { field in
                    TimelineDetailRow(label: field.label, value: field.value)
                }
            }

            Section("Metadata (\(item.metadata.count))") {
                if item.metadata.isEmpty {
                    Text("없음")
                        .foregroundStyle(Theme.Colors.textSecondary)
                } else {
                    ForEach(item.metadata.keys.sorted(), id: \.self) { key in
                        TimelineDetailRow(
                            label: key,
                            value: item.metadata[key]?.description ?? "null",
                            isMonospaced: true
                        )
                    }
                }
            }
        }
        .navigationTitle(item.kind.timelineTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var correlationFields: [TimelineDetailField] {
        switch item.signal {
        case let .log(message):
            [TimelineDetailField(label: "Log ID", value: message.id.uuidString)]
        case let .spanStarted(span):
            [TimelineDetailField(label: "Span ID", value: span.id.uuidString)]
        case let .spanEnded(span):
            [TimelineDetailField(label: "Span ID", value: span.id.uuidString)]
        case let .diagnostic(diagnostic):
            [TimelineDetailField(label: "Diagnostic ID", value: diagnostic.id)]
        case .error, .event, .screenView, .userContext:
            []
        }
    }

    private var signalFields: [TimelineDetailField] {
        switch item.signal {
        case let .log(message):
            return [
                TimelineDetailField(label: "Message", value: message.message),
                TimelineDetailField(label: "File", value: message.fileName),
                TimelineDetailField(label: "Function", value: message.function),
                TimelineDetailField(label: "Line", value: String(message.line)),
            ]
        case let .error(error):
            return [
                TimelineDetailField(label: "Error Type", value: error.errorTypeName),
                TimelineDetailField(label: "Severity", value: error.severity.name),
                TimelineDetailField(label: "File", value: URL(fileURLWithPath: error.file).lastPathComponent),
                TimelineDetailField(label: "Function", value: error.function),
                TimelineDetailField(label: "Line", value: String(error.line)),
            ]
        case let .event(event):
            return [TimelineDetailField(label: "Event Name", value: event.name)]
        case let .screenView(screen):
            return [
                TimelineDetailField(label: "Screen Name", value: screen.name),
                TimelineDetailField(label: "Screen Class", value: screen.screenClass ?? "없음"),
                TimelineDetailField(label: "Previous Screen", value: screen.previousScreen ?? "없음"),
                TimelineDetailField(label: "Sensitive Hint", value: screen.isSensitive ? "예" : "아니요"),
            ]
        case let .spanStarted(span):
            return [
                TimelineDetailField(label: "Span Name", value: span.name),
                TimelineDetailField(label: "시작 시각", value: span.startedAt.formatted(date: .abbreviated, time: .standard)),
                TimelineDetailField(label: "Monotonic Start", value: String(span.monotonicStartNanoseconds)),
            ]
        case let .spanEnded(span):
            return [
                TimelineDetailField(label: "Status", value: span.status.rawValue),
                TimelineDetailField(label: "Monotonic End", value: String(span.monotonicEndNanoseconds)),
            ]
        case let .userContext(context):
            guard let context else {
                return [TimelineDetailField(label: "상태", value: "사용자 컨텍스트 해제")]
            }
            return [
                TimelineDetailField(label: "User ID", value: context.userId ?? "없음"),
                TimelineDetailField(label: "Session ID", value: context.sessionId ?? "없음"),
                TimelineDetailField(label: "Device ID", value: context.deviceId),
                TimelineDetailField(label: "App Version", value: context.appVersion),
                TimelineDetailField(label: "Build", value: context.buildNumber),
                TimelineDetailField(label: "OS", value: context.osVersion),
                TimelineDetailField(label: "Device", value: context.deviceModel),
                TimelineDetailField(label: "Environment", value: context.environment.rawValue),
            ]
        case let .diagnostic(diagnostic):
            return [
                TimelineDetailField(label: "Diagnostic Kind", value: diagnostic.kind.rawValue),
                TimelineDetailField(label: "발생 시각", value: diagnostic.occurredAt.formatted(date: .abbreviated, time: .standard)),
            ]
        }
    }
}

private struct TimelineDetailRow: View {
    let label: String
    let value: String
    var isMonospaced = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(label)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Colors.textSecondary)

            Text(value)
                .font(isMonospaced ? Theme.Typography.mono : Theme.Typography.body)
                .foregroundStyle(Theme.Colors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

private struct TimelineDetailField {
    let label: String
    let value: String
}

private extension TraceChannel {
    var timelineTitle: String {
        switch self {
        case .log: "로그"
        case .error: "에러"
        case .analytics: "분석"
        case .performance: "성능"
        case .userContext: "사용자 컨텍스트"
        case .diagnostic: "진단"
        }
    }
}

private extension TraceTimelineItem.Kind {
    var timelineTitle: String {
        switch self {
        case .log: "로그"
        case .error: "에러"
        case .event: "이벤트"
        case .screen: "화면"
        case .spanStarted: "Span 시작"
        case .spanEnded: "Span 종료"
        case .userContext: "사용자 컨텍스트"
        case .diagnostic: "진단"
        }
    }

    var timelineSystemImage: String {
        switch self {
        case .log: "text.alignleft"
        case .error: "exclamationmark.triangle.fill"
        case .event: "chart.bar.xaxis"
        case .screen: "rectangle.on.rectangle"
        case .spanStarted: "stopwatch"
        case .spanEnded: "stopwatch.fill"
        case .userContext: "person.crop.circle"
        case .diagnostic: "stethoscope"
        }
    }
}

private extension TraceTimelineItem {
    var timelineTint: Color {
        if let level {
            return level.color
        }

        switch channel {
        case .log: return Theme.Colors.textSecondary
        case .error: return Theme.Colors.error
        case .analytics: return Theme.Colors.accent
        case .performance: return Theme.Colors.debug
        case .userContext: return Color.purple
        case .diagnostic: return Theme.Colors.warning
        }
    }

    var accessibilitySummary: String {
        var values = [
            "Channel \(channel.timelineTitle)",
            "Category \(category)",
            timestamp.formatted(date: .omitted, time: .standard),
        ]
        if let level {
            values.append("Level \(level.name)")
        }
        if let contextID {
            values.append("Context \(contextID)")
        }
        return values.joined(separator: ", ")
    }
}

#Preview {
    LiveTimelineView()
}
