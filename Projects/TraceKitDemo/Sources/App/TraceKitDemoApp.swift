// TraceKitDemoApp.swift
// TraceKitDemo
//
// Created by jimmy on 2025-12-15.

import SwiftUI
import TraceKit

@main
struct TraceKitDemoApp: App {
    @State private var isConfigured = false

    var body: some Scene {
        WindowGroup {
            Group {
                if isConfigured {
                    MainTabView()
                } else {
                    ProgressView("TraceKit 초기화 중...")
                }
            }
                .preferredColorScheme(.dark)
                .task {
                    guard !isConfigured else { return }

                    await TraceKitSetup.configure()
                    await TraceKit.async.info("TraceKitDemo 앱이 시작되었습니다", category: "App")
                    isConfigured = true
                }
        }
    }
}
