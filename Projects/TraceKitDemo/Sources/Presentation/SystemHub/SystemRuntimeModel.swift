// SystemRuntimeModel.swift
// TraceKitDemo
//
// Created by JunyoungJung on 2026-08-25.

import Foundation
import TraceKit

@MainActor
final class SystemRuntimeModel: ObservableObject {
    enum BufferingMode: String, CaseIterable, Identifiable {
        case immediate
        case bounded

        var id: Self { self }

        var title: String {
            switch self {
            case .immediate: "즉시"
            case .bounded: "버퍼"
            }
        }
    }

    enum ApplyState: Equatable {
        case idle
        case applying
        case applied
        case dirty
        case rejected
    }

    enum FlushState: Equatable {
        case idle
        case flushing
        case completed
    }

    typealias Configure = @MainActor (TraceRuntimeConfiguration) async -> Bool
    typealias Flush = @MainActor () async -> Void

    @Published var minimumLevel: TraceLevel = .verbose
    @Published var sampleRate = 1.0
    @Published var bufferingMode: BufferingMode = .bounded
    @Published var bufferCount = 100
    @Published var flushInterval = 5.0

    @Published private var lastApplyState: ApplyState = .idle
    @Published private(set) var flushState: FlushState = .idle
    @Published private(set) var lastAppliedConfiguration: TraceRuntimeConfiguration?

    private let configure: Configure
    private let flushAction: Flush

    init(
        configure: @escaping Configure = { await TraceKit.configure($0) },
        flush: @escaping Flush = { await TraceKit.flush() }
    ) {
        self.configure = configure
        flushAction = flush
    }

    var configuration: TraceRuntimeConfiguration {
        TraceRuntimeConfiguration(
            minimumLevel: minimumLevel,
            defaultPolicy: DestinationPolicy(sampleRate: sampleRate),
            logBuffering: bufferingMode == .immediate
                ? .immediate
                : .bounded(maxCount: bufferCount, flushEvery: flushInterval)
        )
    }

    var hasUnappliedChanges: Bool {
        lastAppliedConfiguration.map { $0 != configuration } ?? false
    }

    var applyState: ApplyState {
        lastApplyState == .applied && hasUnappliedChanges ? .dirty : lastApplyState
    }

    func apply() async {
        guard applyState != .applying else { return }

        lastApplyState = .applying
        let candidate = configuration
        let accepted = await configure(candidate)
        if accepted {
            lastAppliedConfiguration = candidate
        }
        lastApplyState = accepted ? .applied : .rejected
    }

    func flush() async {
        guard flushState != .flushing else { return }

        flushState = .flushing
        await flushAction()
        flushState = .completed
    }
}
