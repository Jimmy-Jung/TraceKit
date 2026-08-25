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
            // scene별 TraceContextID를 environment로 하위 전파한다 (§4.9.5, R-6).
            // 하위 뷰는 @Environment(\.traceContextID)로 읽는다.
            TraceContextScope {
                Group {
                    if isConfigured {
                        MainTabView()
                    } else {
                        ProgressView("TraceKit 초기화 중...")
                    }
                }
            }
                .preferredColorScheme(.dark)
                .task {
                    guard !isConfigured else { return }

                    await TraceKitSetup.configure()
                    await TraceKit.info("TraceKitDemo 앱이 시작되었습니다", category: "App")
                    isConfigured = true
                }
        }
    }
}
