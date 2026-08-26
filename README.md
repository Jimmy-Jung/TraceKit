# TraceKit

[![Swift](https://img.shields.io/badge/Swift-tools%205.9-orange.svg)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS%20%7C%20visionOS-lightgrey.svg)](https://www.apple.com)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen.svg)](https://swift.org/package-manager/)
[![License](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

TraceKit은 로그, 에러, 분석, 화면, 성능, 사용자 컨텍스트, OS 진단을 하나의 타입 안전한 async API로 수집하고 목적지별로 전달하는 Swift 패키지입니다. Core는 외부 벤더 SDK에 의존하지 않습니다.

```text
앱 코드 → TraceKit static async API
              │
              ▼
       privacy boundary
   sanitizer · allowlist · persistence
              │
              ▼
          TraceRouter
   policy · buffering · ordered delivery
      ├─ Log: Console · OSLog · File
      ├─ Error
      ├─ Analytics: Event · Screen
      ├─ Performance: Span
      ├─ User context
      └─ Diagnostic
```

## 주요 기능

- `await TraceKit.info(...)` 형태의 정적 async API
- `TraceMetadataValue` 기반 타입 안전 metadata
- 로그·에러·분석·성능·사용자·진단의 채널별 destination protocol
- actor 기반 상태 관리와 destination별 순서 보장
- 빌드 시 고정되는 `TracePrivacyPolicy`와 검증 가능한 `TraceRuntimeConfiguration` 분리
- 레벨·카테고리 조기 필터, 초기화 전 pending replay
- 목적지별 sampling, rate limit, 로그 buffering
- 민감 문자열 마스킹과 error allowlist
- bounded 파일 로그와 선택적 crash snapshot 보존
- iOS 데모의 Firebase, Sentry, Mixpanel adapter 예제

## 요구사항

| 항목 | 최소 버전 |
|---|---|
| iOS | 15.0 |
| macOS | 12.0 |
| tvOS | 15.0 |
| watchOS | 8.0 |
| visionOS | 1.0 |
| SwiftPM manifest | 5.9 |

## 설치

### Xcode

File → Add Package Dependencies에서 다음 URL을 추가합니다.

```text
https://github.com/Jimmy-Jung/TraceKit.git
```

### Package.swift

```swift
dependencies: [
    .package(
        url: "https://github.com/Jimmy-Jung/TraceKit.git",
        from: "1.3.0"
    ),
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "TraceKit", package: "TraceKit"),
        ]
    ),
]
```

## 빠른 시작

앱 시작 시 destination을 구성하고 공유 인스턴스를 한 번 빌드합니다.

```swift
import TraceKit

await TraceKitBuilder()
    .addConsole(formatter: PrettyTraceFormatter.verbose)
    .addOSLog()
    .addFile(
        retentionPolicy: .default,
        buffering: .bounded(maxCount: 100, flushEvery: 5)
    )
    .withDefaultContextProvider(environment: .production)
    .withCrashPreservation(count: 50)
    .applyLaunchArguments()
    .buildAsShared()

await TraceKit.installSignalHandlers()
```

그 뒤에는 어디서든 정적 async API를 사용합니다. `buildAsShared()` 이전 호출도 pending buffer에 저장됐다가 구성 직후 원래 순서로 재생됩니다.

```swift
await TraceKit.info(
    "API 응답 수신",
    category: "Network",
    metadata: [
        "status_code": .int(200),
        "elapsed_ms": .double(128.4),
        "cache_hit": .bool(false),
    ]
)

await TraceKit.track(
    "checkout_completed",
    properties: [
        "amount": .int(59_800),
        "currency": .string("KRW"),
    ]
)

await TraceKit.trackScreen(
    "Checkout",
    screenClass: "CheckoutView"
)

await TraceKit.setUser(
    id: "stable-user-id",
    attributes: ["plan": .string("premium")]
)
```

로그 레벨은 `verbose`, `debug`, `info`, `warning`, `error`, `fatal`을 제공합니다.

## 에러와 성능 계측

에러 객체는 error channel로 보내고, async 작업은 `measure` 또는 수동 span으로 측정합니다.

```swift
do {
    try await checkout()
} catch {
    await TraceKit.record(
        error,
        severity: .error,
        category: "Checkout",
        metadata: ["step": .string("payment")]
    )
}

let profile = try await TraceKit.measure(
    name: "profile_load",
    category: "Profile"
) {
    try await loadProfile()
}

let span = await TraceKit.startSpan(
    name: "image_upload",
    category: "Upload"
)
// 작업 수행
await TraceKit.endSpan(span, status: .success)
```

## 개인정보 경계

`TracePrivacyPolicy`는 build 시 고정되며 Remote Config 같은 런타임 설정이 완화할 수 없습니다. sanitizer, metadata·error allowlist, 사용자 식별자, 디스크 영속화 허용 여부를 여기서 결정합니다.

```swift
let privacyPolicy = TracePrivacyPolicy(
    allowedMetadataKeys: ["request_id", "status_code", "elapsed_ms"],
    allowsUserIdentifier: false,
    allowsPersistence: false,
    allowedErrorTypeNames: ["MyApp.APIError"],
    unknownErrorPolicy: .replaceWithSafeEnvelope,
    sanitizer: DefaultTraceSanitizer()
)

await TraceKitBuilder()
    .addConsole()
    .withPrivacyPolicy(privacyPolicy)
    .buildAsShared()
```

기본 sanitizer는 문자열의 이메일, 카드 번호 등 정의된 민감 패턴을 destination 전달 전에 마스킹합니다. 식별자와 개인정보 허용 범위는 제품 정책에 맞게 더 좁게 설정하세요.

## 런타임 설정

`TraceRuntimeConfiguration`은 최소 레벨, 카테고리, 목적지 정책, 활성 destination, 로그 buffering처럼 운영 중 조정해도 되는 값만 가집니다. 유효하지 않은 값은 적용하지 않고 `false`를 반환합니다.

```swift
let configuration = TraceRuntimeConfiguration(
    minimumLevel: .warning,
    enabledCategories: ["Network", "Checkout"],
    defaultPolicy: DestinationPolicy(
        sampleRate: 0.5,
        rateLimit: .perMinute(120)
    ),
    disabledDestinationIDs: ["file"],
    logBuffering: .bounded(maxCount: 50, flushEvery: 2)
)

let accepted = await TraceKit.configure(configuration)
if accepted {
    await TraceKit.flush()
}
```

지속적으로 설정을 공급하려면 `TraceConfigProvider`를 구현하고 builder의 `withConfigProvider(_:)`에 연결합니다. TraceKitDemo의 Firebase Remote Config는 이 stream을 사용합니다.

## Launch Arguments

`applyLaunchArguments()`를 사용하면 다음 인자를 초기 구성에 반영합니다.

| 인자 | 동작 |
|---|---|
| `-logLevel DEBUG` | 최소 로그 레벨 변경 |
| `-logFilter Network,Checkout` | 허용 카테고리 지정 |
| `-sampleRate 0.5` | 기본 destination sampling 변경 |
| `-bufferSize 100` | bounded 로그 버퍼 크기 변경 |
| `-flushInterval 5` | 로그 flush 주기 변경 |
| `-disableConsole`, `-disableOSLog`, `-disableFile` | 내장 destination 비활성화 |
| `-disableDestination <identifier>` | custom destination 비활성화 |
| `-disableMasking` | Debug build에서만 마스킹 비활성화 |

Release build에서는 런치 인자로 마스킹을 끌 수 없습니다.

## 외부 서비스 adapter

Core는 벤더 SDK 대신 다음 channel protocol만 제공합니다.

| 채널 | Protocol |
|---|---|
| Log | `TraceLogDestination` |
| Error | `TraceErrorDestination` |
| Analytics | `TraceAnalyticsDestination` |
| Performance | `TracePerformanceDestination` |
| User context | `TraceUserContextDestination` |
| Diagnostic | `TraceDiagnosticDestination` |

adapter는 필요한 protocol만 구현하고 채널별 builder 메서드로 등록합니다. 한 adapter가 여러 채널을 처리할 때는 같은 `identifier`와 같은 인스턴스를 사용합니다.

```swift
let analyticsAdapter = MyAnalyticsTraceDestination()

await TraceKitBuilder()
    .addConsole()
    .addAnalyticsDestination(analyticsAdapter)
    .addUserContextDestination(analyticsAdapter)
    .buildAsShared()
```

iOS 전용 실제 구현과 콘솔 결과는 [TraceKitDemo 실사용 가이드](./Projects/TraceKitDemo/README.md), adapter 작성 원칙은 [외부 연동 가이드](./Documents/05-외부-연동.md)를 참고하세요.

## 실전 도입 가이드

TraceKitDemo를 Firebase, Sentry, Mixpanel에 연결해 검증하면서 확인한 권장 순서입니다. 외부 콘솔부터 보면 SDK 설정 문제와 TraceKit pipeline 문제를 구분하기 어렵기 때문에 로컬에서 바깥쪽으로 한 단계씩 확인합니다.

1. `TracePrivacyPolicy`와 event/property allowlist를 먼저 확정합니다.
2. 필요한 벤더 SDK를 앱의 Infrastructure 계층에서 초기화하고 adapter를 등록합니다.
3. 앱 시작 지점에서 `buildAsShared()`를 한 번만 완료합니다.
4. scene/session별 `TraceContextID`를 정하고 화면·이벤트·에러·span에 같은 값을 전달합니다.
5. 로그인 성공, 계정 전환, logout 지점에 `setUser`를 연결합니다.
6. 로컬 destination에서 signal과 metadata를 먼저 확인한 뒤 외부 콘솔을 확인합니다.
7. crash를 재현하기 전에 해당 바이너리의 dSYM을 생성하고 사용하는 crash backend마다 업로드합니다.

### 화면과 사용자 여정 연결

`contextID`가 같아야 Core가 현재 화면과 `Previous Screen`을 같은 여정으로 연결할 수 있습니다. 논리적 화면 이름과 실제 UI 타입은 구분하세요. 하나의 SwiftUI 화면에서 checkout 단계를 시뮬레이션한다면 이름은 `ProductList`, `Cart`, `Checkout`으로 바꿀 수 있지만 `screenClass`는 실제 타입인 `CheckoutContainerView`로 유지합니다.

```swift
import UIKit

func recordCheckout(in scene: UIWindowScene) async {
    let contextID = TraceContextID(scene.session.persistentIdentifier)

    await TraceKit.trackScreen(
        "Checkout",
        contextID: contextID,
        screenClass: "CheckoutContainerView"
    )

    await TraceKit.track(
        "checkout_completed",
        contextID: contextID,
        properties: [
            "amount": .int(59_800),
            "currency": .string("KRW"),
        ]
    )
}
```

SwiftUI에서는 scene ID가 준비되기 전 첫 프레임에 화면을 보내지 마세요. `contextID == nil`이면 보류하고, 같은 ID에 대해 한 번만 보고해야 자동/수동 중복 집계를 피할 수 있습니다. iPad multi-window 앱은 scene 종료 시 `removeScreenContext(for:)`로 저장된 화면 컨텍스트도 정리합니다.

### 시행착오로 확인한 주의사항

| 주제 | 적용 규칙 |
|---|---|
| Adapter 상태 | “등록됨”은 설정 파일을 읽고 adapter를 연결했다는 뜻일 뿐입니다. 실제 수신은 로컬 signal → adapter 상태 → 외부 콘솔 순으로 확인합니다. |
| 로그와 issue | Crashlytics와 Sentry의 log는 보통 breadcrumb입니다. 로그만으로 issue가 생기지 않으므로 검증할 때 같은 `contextID`의 `record(_:)` 또는 실제 crash를 뒤이어 발생시킵니다. |
| 자동 계측 | Firebase 자동 화면 보고, Mixpanel automatic events, Sentry 자동 performance tracing을 TraceKit 수동 계측과 함께 켜지 않습니다. 한 벤더에서 같은 이벤트가 두 번 보이면 자동 수집과 중복 등록부터 확인합니다. |
| 여러 벤더 fan-out | 같은 TraceKit event가 Firebase와 Mixpanel에 각각 한 번 보이는 것은 정상입니다. Crashlytics/Sentry는 장애 분석, Mixpanel은 제품 분석 용도이므로 결과 화면과 성공 기준이 다릅니다. |
| Adapter 인스턴스 | 한 벤더가 여러 channel protocol을 구현하면 같은 인스턴스를 각 채널에 등록합니다. `identifier`는 벤더 제품 단위로 전역 고유해야 합니다. |
| User identity | 이메일이나 마스킹된 값을 ID로 쓰지 않습니다. 로그인 성공 후 안정적인 내부 ID를 설정하고, 계정 전환은 새 ID를 전달하며, 모든 logout 경로에서 `TraceKit.setUser(id: nil)`을 호출합니다. |
| 개인정보 | sanitizer를 켜도 허용된 원본 `Error`의 `NSError.userInfo`나 `localizedDescription`까지 정제되는 것은 아닙니다. error payload 자체에 PII를 넣지 않습니다. |
| Remote Config | 최소 레벨·sampling·rate limit·destination 활성화만 운영 중 변경합니다. sanitizer, persistence, 사용자 식별자 허용 같은 개인정보 경계는 원격 설정으로 완화하지 않습니다. |
| Destination 재활성화 | 사용자 컨텍스트 channel과 event channel에 같은 adapter를 등록해, 재활성화 후 최신 정제 user context가 다음 event보다 먼저 도달하게 합니다. |
| Crash recovery | `CrashTracePreserver.recover()`는 첫 호출에서 marker와 snapshot을 소비합니다. 앱 시작 시 한 번만 복구하고 여러 화면이 필요하면 결과를 보관해 공유합니다. |

### dSYM과 crash backend

심볼 업로드 성공은 crash 수집 성공과 별개입니다. 실제 crash를 만들기 전에 다음을 확인하세요.

- 배포 빌드는 `DEBUG_INFORMATION_FORMAT = dwarf-with-dsym`으로 생성합니다. Debug 바이너리로 검증하려면 해당 빌드에도 같은 설정을 명시합니다.
- `xcrun dwarfdump --uuid`로 실행 바이너리와 dSYM의 UUID가 같은지 확인합니다.
- Firebase Crashlytics 업로드와 Sentry symbol upload는 서로 대체되지 않습니다. 사용하는 backend마다 같은 빌드의 dSYM을 업로드합니다.
- 업로드 후 반드시 같은 바이너리로 crash를 재현합니다. 다시 빌드하면 UUID가 바뀌므로 새 dSYM이 필요합니다.
- 외부 콘솔의 처리 지연과 시간 필터를 고려하되, “등록됨” 또는 업로드 명령 성공만으로 symbolication 완료를 단정하지 않습니다.

Crash snapshot 복구 방식은 [CrashTracePreserver 가이드](./Projects/TraceKit/Sources/Crash/CRASH_PRESERVER_GUIDE.md), 실제 dSYM 검증 순서는 [TraceKitDemo 문제 해결](./Projects/TraceKitDemo/README.md#dsym을-먼저-준비하는-이유)을 참고하세요.

## TraceKitDemo

`Projects/TraceKitDemo`는 다음 흐름을 실제 화면에서 재현합니다.

- 로그 6단계, typed error, event, screen, user, span, privacy
- 성공·실패·취소 통합 시나리오와 Timeline 상관관계
- runtime configuration, Firebase Remote Config, 파일 로그, crash recovery
- Firebase Analytics/Crashlytics/Performance, Sentry, Mixpanel adapter
- Firebase·Sentry·Mixpanel 실제 콘솔 결과와 로그 breadcrumb 비교
- [Mixpanel Insights 화면 조회수와 Flows 사용자 여정, 앱 구현 코드](./Projects/TraceKitDemo/README.md#mixpanel)

[앱 전체 화면과 실행 방법 보기 →](./Projects/TraceKitDemo/README.md)

## 테스트

```bash
swift test
```

Demo는 별도 Tuist 프로젝트입니다.

```bash
cd Projects/TraceKitDemo
tuist install
tuist generate --no-open
xcodebuild test \
  -workspace TraceKitDemo.xcworkspace \
  -scheme TraceKitDemo \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

## 문서

- [아키텍처 결정 기록](./Documents/TraceKit_ADR.md)
- [아키텍처 리뷰](./Documents/TraceKit_Architecture_Review.md)
- [TraceKitDemo 실사용 가이드](./Projects/TraceKitDemo/README.md)
- [외부 adapter 작성 가이드](./Projects/TraceKitDemo/Sources/Infrastructure/ADAPTER_GUIDE.md)

`Documents/00-목차.md`부터 `09-멀티플랫폼-지원.md`까지의 문서는 1.x API 기록이며, 현재 async semantic-channel API로의 개정이 완료되지 않았습니다.

## 라이선스

MIT License. 자세한 내용은 [LICENSE](LICENSE)를 참고하세요.
