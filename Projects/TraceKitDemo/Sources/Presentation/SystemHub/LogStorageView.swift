// LogStorageView.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import SwiftUI
import UIKit

struct LogStorageView: View {
    @ObservedObject var model: SettingsViewModel
    @State private var deletionRequest: LogDeletionRequest?

    var body: some View {
        Form {
            Section {
                SystemKeyValueRow("파일") {
                    Text("\(model.logFiles.count)개")
                }
                SystemKeyValueRow("전체 크기") {
                    Text(model.totalLogSize)
                }

                Button {
                    model.loadLogFiles()
                } label: {
                    Label("목록 새로고침", systemImage: "arrow.clockwise")
                        .frame(minHeight: 44)
                }
            }

            Section("로그 파일") {
                if model.isLoadingFiles {
                    ProgressView("파일을 읽는 중")
                } else if model.logFiles.isEmpty {
                    ContentUnavailableView(
                        "저장된 로그 없음",
                        systemImage: "doc.text.magnifyingglass",
                        description: Text("파일 destination이 기록한 로그가 여기에 표시됩니다.")
                    )
                } else {
                    ForEach(model.logFiles) { file in
                        LogStorageRow(
                            file: file,
                            onView: { model.viewFileContent(file) },
                            onShare: { model.shareFile(file) },
                            onDelete: { deletionRequest = .file(file) }
                        )
                    }
                }
            }

            if !model.logFiles.isEmpty {
                Section {
                    Button {
                        model.shareAllLogs()
                    } label: {
                        Label("전체 로그 공유", systemImage: "square.and.arrow.up")
                            .frame(minHeight: 44)
                    }

                    Button(role: .destructive) {
                        deletionRequest = .all
                    } label: {
                        Label("전체 로그 삭제", systemImage: "trash")
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $model.showingFileContent) {
            NavigationStack {
                ScrollView {
                    Text(model.selectedFileContent ?? "")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle("Log Content")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("완료") { model.showingFileContent = false }
                    }
                }
            }
        }
        .sheet(isPresented: $model.showingShareSheet) {
            if let url = model.fileToShare {
                SystemShareSheet(items: [url])
            }
        }
        .confirmationDialog(
            "로그를 삭제할까요?",
            isPresented: deletionDialogPresented,
            titleVisibility: .visible,
            presenting: deletionRequest
        ) { request in
            Button(request.buttonTitle, role: .destructive) {
                switch request {
                case let .file(file): model.deleteFile(file)
                case .all: model.deleteAllLogs()
                }
                deletionRequest = nil
            }
            Button("취소", role: .cancel) {
                deletionRequest = nil
            }
        } message: { request in
            Text(request.message)
        }
    }

    private var deletionDialogPresented: Binding<Bool> {
        Binding(
            get: { deletionRequest != nil },
            set: { if !$0 { deletionRequest = nil } }
        )
    }
}

private enum LogDeletionRequest {
    case file(LogFileInfo)
    case all

    var buttonTitle: String {
        switch self {
        case .file: "파일 삭제"
        case .all: "전체 삭제"
        }
    }

    var message: String {
        switch self {
        case let .file(file): "\(file.name)은 복구할 수 없습니다."
        case .all: "저장된 모든 로그 파일은 복구할 수 없습니다."
        }
    }
}

private struct LogStorageRow: View {
    let file: LogFileInfo
    let onView: () -> Void
    let onShare: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(file.name)
                .font(.system(.body, design: .monospaced))
                .lineLimit(2)
            Text("\(file.formattedSize) · \(file.formattedDate)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button(action: onView) {
                    Label("보기", systemImage: "doc.text")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("\(file.name) 보기")

                Button(action: onShare) {
                    Label("공유", systemImage: "square.and.arrow.up")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("\(file.name) 공유")

                Button(role: .destructive, action: onDelete) {
                    Label("삭제", systemImage: "trash")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("\(file.name) 삭제")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}

private struct SystemShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
