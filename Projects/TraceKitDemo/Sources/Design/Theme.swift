// Theme.swift
// TraceKitDemo
//
// Created by jimmy on 2025-12-15.

import SwiftUI
import UIKit

enum Theme {
    // MARK: - Colors

    enum Colors {
        static let background = Color(uiColor: .systemBackground)
        static let surface = Color(uiColor: .secondarySystemBackground)
        static let surfaceElevated = Color(uiColor: .tertiarySystemBackground)

        static let textPrimary = Color.primary
        static let textSecondary = Color.secondary
        static let textTertiary = Color(uiColor: .secondaryLabel)

        static let accent = Color(uiColor: .systemTeal)
        static let accentMuted = Color(uiColor: .systemTeal).opacity(0.16)
        static let onAccent = Color.black
        static let information = Color(uiColor: .systemBlue)
        static let success = Color(uiColor: .systemGreen)

        static let border = Color(uiColor: .separator)
        static let divider = Color(uiColor: .separator)

        // Log Level Colors
        static let verbose = Color(uiColor: .secondaryLabel)
        static let debug = Color(uiColor: .systemIndigo)
        static let info = information
        static let warning = Color(uiColor: .systemOrange)
        static let error = Color(uiColor: .systemRed)
        static let fatal = Color(uiColor: .systemPink)
    }

    // MARK: - Typography

    enum Typography {
        static let largeTitle = Font.largeTitle.bold()
        static let title = Font.title2.weight(.semibold)
        static let headline = Font.headline
        static let body = Font.body
        static let caption = Font.caption
        static let mono = Font.system(.caption, design: .monospaced)
        static let monoSmall = Font.system(.caption2, design: .monospaced)
    }

    // MARK: - Spacing

    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    // MARK: - Radius

    enum Radius {
        static let sm: CGFloat = 6
        static let md: CGFloat = 10
        static let lg: CGFloat = 16
    }
}

// MARK: - TraceLevel Color Extension

import TraceKit

extension TraceLevel {
    var color: Color {
        switch self {
        case .verbose: Theme.Colors.verbose
        case .debug: Theme.Colors.debug
        case .info: Theme.Colors.info
        case .warning: Theme.Colors.warning
        case .error: Theme.Colors.error
        case .fatal: Theme.Colors.fatal
        }
    }
}
