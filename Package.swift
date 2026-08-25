// swift-tools-version: 5.9
// Package.swift
// TraceKit
//
// Created by JunyoungJung on 2026-08-25.
//
// tools-version 5.9 단일 매니페스트 — Swift 5.9(Xcode 15 계열)와 Swift 6 툴체인이
// 같은 소스를 함께 읽습니다. 소스와 매니페스트는 각각 단일 세트로 유지합니다.
//
// `swiftLanguageVersions: [.v5]`는 **language mode**를 Swift 5로 고정한다는 뜻이며
// "Swift 6 mode 지원"과는 별개의 계약입니다(§4.7). Swift 5 모드에서는 strict
// concurrency 위반이 경고로만 노출되므로, CI는 아래 명령으로 경고를 에러로 승격해
// 두 모드의 동시성 안전성을 같은 수준으로 유지합니다.
//
//     swift test -Xswiftc -warnings-as-errors
//
// 코어 제품의 외부 의존성은 영구적으로 0입니다 (`dependencies: []`).

import PackageDescription

let package = Package(
    name: "TraceKit",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v8),
        .visionOS(.v1)
    ],
    products: [
        // 코어 TraceKit 프레임워크 — 유일한 SPM 제품
        .library(
            name: "TraceKit",
            targets: ["TraceKit"]
        )
    ],
    dependencies: [],
    targets: [
        // MARK: - Core TraceKit Target
        .target(
            name: "TraceKit",
            dependencies: ["TraceKitSignalHandler"],
            path: "Projects/TraceKit/Sources",
            exclude: [
                "Crash/CRASH_PRESERVER_GUIDE.md"
            ],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),

        // MARK: - 내부 C 타깃 (외부 의존성 아님)
        .target(
            name: "TraceKitSignalHandler",
            path: "Projects/TraceKitSignalHandler",
            publicHeadersPath: "include"
        ),

        .executableTarget(
            name: "TraceKitSignalHandlerTestHelper",
            dependencies: ["TraceKitSignalHandler"],
            path: "Projects/TraceKitSignalHandlerTestHelper"
        ),

        // MARK: - TraceKit Tests
        .testTarget(
            name: "TraceKitTests",
            dependencies: [
                "TraceKit",
                "TraceKitSignalHandler",
                "TraceKitSignalHandlerTestHelper"
            ],
            path: "Projects/TraceKit/Tests"
        )
    ],
    swiftLanguageVersions: [.v5]
)
