// MainTabView.swift
// TraceKitDemo
//
// Created by jimmy on 2025-12-15.

import SwiftUI

struct MainTabView: View {
    @State private var selectedTab: Tab = .featureLab

    enum Tab: Hashable {
        case featureLab
        case timeline
        case scenarios
        case uikitDemo
        case system

        var title: String {
            switch self {
            case .featureLab: "실험실"
            case .timeline: "타임라인"
            case .scenarios: "시나리오"
            case .uikitDemo: "UIKit"
            case .system: "시스템"
            }
        }

        var icon: String {
            switch self {
            case .featureLab: "hammer"
            case .timeline: "waveform.path.ecg"
            case .scenarios: "point.3.connected.trianglepath.dotted"
            case .uikitDemo: "rectangle.3.group.bubble"
            case .system: "gearshape"
            }
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            FeatureLabView(onShowTimeline: showTimeline)
                .tag(Tab.featureLab)
                .tabItem {
                    Label(Tab.featureLab.title, systemImage: Tab.featureLab.icon)
                }

            LiveTimelineView()
                .tag(Tab.timeline)
                .tabItem {
                    Label(Tab.timeline.title, systemImage: Tab.timeline.icon)
                }

            IntegrationScenariosView(onShowTimeline: showTimeline)
                .tag(Tab.scenarios)
                .tabItem {
                    Label(Tab.scenarios.title, systemImage: Tab.scenarios.icon)
                }

            UIKitDemoView(onShowTimeline: showTimeline)
                .tag(Tab.uikitDemo)
                .tabItem {
                    Label(Tab.uikitDemo.title, systemImage: Tab.uikitDemo.icon)
                }

            SystemHubView()
                .tag(Tab.system)
                .tabItem {
                    Label(Tab.system.title, systemImage: Tab.system.icon)
                }
        }
        .tint(Theme.Colors.accent)
    }

    private func showTimeline() {
        selectedTab = .timeline
    }
}

#Preview {
    MainTabView()
}
