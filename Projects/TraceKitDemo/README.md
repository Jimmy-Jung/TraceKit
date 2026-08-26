# TraceKitDemo

작성: JunyoungJung · 2026-08-25

TraceKit의 로그, 에러, 분석, 성능, 사용자 컨텍스트, 진단 채널을 한 앱에서 실행하고 결과를 확인하는 iOS 데모입니다. Core `TraceKit`은 벤더 SDK를 알지 못하며, 데모 앱의 adapter가 Firebase, Sentry, Mixpanel로 변환합니다.

> 이 문서의 앱·콘솔 이미지는 로컬 데모를 실행해 캡처한 실제 화면입니다. 프로젝트 토큰, DSN, 이메일 등 비밀정보와 개인 식별값은 포함하지 않으며, IP 기반 위치 영역은 마스킹했습니다.

## 한눈에 보기

```text
Feature Lab / Scenarios
          │
          ▼
       TraceKit
          │  privacy policy → sanitizer → destination policy
          ├─ Local: OSLog · File · In-memory Timeline
          ├─ Firebase: Analytics · Crashlytics · Performance · Remote Config
          ├─ Sentry: Breadcrumb · Errors · Transactions · User
          └─ Mixpanel: Events · Screen Viewed · Identity/People
```

| 확인하려는 기능 | 앱 화면 | 외부 결과 |
|---|---|---|
| 로그 레벨, typed error, 이벤트, 화면, 사용자, span, privacy | Feature Lab | Timeline, Firebase, Sentry, Mixpanel |
| 실제 성공·실패·취소 흐름 | Scenarios | 이벤트·에러·span의 상관관계 |
| 로컬 수신 결과와 metadata | Timeline | 외부 콘솔을 열지 않아도 즉시 검증 |
| 런타임 정책, Remote Config, 파일, 크래시, adapter 상태 | System Hub | 운영 제어와 장애 복구 경계 |

## 실행 준비

### 요구사항

- Xcode 및 iOS 17 이상 Simulator
- [Tuist](https://tuist.io/) 4.118.1
- Firebase, Sentry, Mixpanel은 선택 사항입니다. 설정 파일이 없으면 해당 adapter만 비활성화됩니다.

### 프로젝트 생성과 실행

```bash
cd Projects/TraceKitDemo
tuist install
tuist generate --no-open
open TraceKitDemo.xcworkspace
```

`TraceKitDemo` scheme을 선택해 Simulator에서 실행합니다.

### 외부 서비스 설정

| 서비스 | 로컬 설정 파일 | 저장소 예시 | 초기화되지 않는 조건 |
|---|---|---|---|
| Firebase | `Resources/GoogleService-Info.plist` | `GoogleService-Info.plist.example` | 파일 없음 |
| Sentry | `Resources/Sentry.plist` | `Sentry.plist.example` | 파일 없음, 빈 DSN |
| Mixpanel | `Resources/MixpanelConfig.plist` | `Mixpanel.plist.example` | 파일 없음, 빈 값, 예시 token |

실제 설정 파일은 모두 Git ignore 대상입니다. Mixpanel 설정은 다음처럼 Debug와 Release를 분리합니다.

```xml
<key>DebugToken</key>
<string>개발 프로젝트 토큰</string>
<key>ReleaseToken</key>
<string></string>
```

Release token은 배포용 Mixpanel 프로젝트를 준비한 뒤에만 입력합니다. Project Token은 수집 프로젝트를 식별하는 값이며 관리자 API secret은 아니지만, 소스에 직접 적지 않아 환경 혼입과 실수로 인한 전송을 방지합니다.

## 앱 화면

> 세로형 화면은 문서 가독성을 위해 축소했습니다. 이미지를 누르면 원본 크기로 볼 수 있습니다.

### 1. Feature Lab

<p align="center">
  <a href="Docs/Screenshots/app/01-feature-lab.png"><img src="Docs/Screenshots/app/01-feature-lab.png" alt="Feature Lab" width="360"></a>
</p>

로그 6단계, 분석 이벤트, 화면 조회, 로그인/로그아웃, typed error, 성공·실패·취소 측정, 수동 span, MetricKit 진단 fixture, 개인정보 마스킹을 독립적으로 실행합니다. 각 버튼은 “요청됨”만 표시하고 실제 수신 결과는 Timeline에서 확인합니다.

Value Moment로 선택한 `feature_lab_action_tap`은 버튼 동작이 실행되는 위치에서 고정 이름과 평평한 property를 전송합니다.

```swift
await TraceKit.track(
    "feature_lab_action_tap",
    contextID: contextID,
    properties: [
        "element_id": .string("analytics_event"),
        "element_type": .string("button"),
    ]
)
```

사용자 식별은 이메일 대신 안정적인 내부 ID를 사용하며, logout에서 `nil`을 전달합니다. Mixpanel adapter는 계정 전환 시 `reset → identify`, logout 시 `reset` 순서를 보장합니다.

```swift
await TraceKit.setUser(
    id: "demo-user",
    attributes: ["plan": .string("demo")]
)

await TraceKit.setUser(id: nil)
```

데모에는 실제 회원가입 저장 흐름이 없으므로 가짜 `sign_up_completed` 이벤트를 만들지 않습니다. 제품 앱에서는 사용자 레코드 생성이 성공한 뒤 `identify → people.set → sign_up_completed` 순서로 연결하세요.

### 2. Live Timeline

<p align="center">
  <a href="Docs/Screenshots/app/02-live-timeline.png"><img src="Docs/Screenshots/app/02-live-timeline.png" alt="Live Timeline" width="360"></a>
  <a href="Docs/Screenshots/app/03-timeline-detail.png"><img src="Docs/Screenshots/app/03-timeline-detail.png" alt="Timeline detail" width="360"></a>
</p>

모든 semantic channel을 한 목록으로 모읍니다. 검색, 채널 필터, 자동 스크롤, 전체 삭제를 지원하며 항목을 누르면 원본 message, metadata, `contextID`, correlation 정보를 확인할 수 있습니다. 외부 벤더 전송 여부와 별개로 pipeline 입력이 정상인지 먼저 판별할 때 사용합니다.

화면마다 scene 범위 `TraceContextID`를 환경으로 전달하고, `trackScreen` modifier가 context가 준비된 뒤 한 번만 보고합니다.

```swift
TraceContextScope {
    MainTabView()
}

FeatureLabView()
    .trackScreen(
        "FeatureLab",
        contextID: contextID,
        screenClass: "FeatureLabView"
    )
```

### 3. Integration Scenarios

<p align="center">
  <a href="Docs/Screenshots/app/04-integration-scenarios.png"><img src="Docs/Screenshots/app/04-integration-scenarios.png" alt="Integration Scenarios" width="360"></a>
</p>

결제 성공, 카드 한도 초과, 사용자 취소를 같은 흐름에서 재현합니다. 한 번의 사용자 행동에서 로그·이벤트·typed error·span이 어떻게 함께 생성되고 같은 `contextID`로 연결되는지 확인할 수 있습니다.

```swift
let span = await TraceKit.startSpan(
    name: "demo_checkout_success",
    category: "Checkout",
    contextID: contextID
)

await TraceKit.track(
    "checkout_completed",
    contextID: contextID,
    properties: ["amount": .int(59_800), "currency": .string("KRW")]
)
await TraceKit.endSpan(span, status: .success)
```

### 4. System Hub

<p align="center">
  <a href="Docs/Screenshots/app/05-system-hub.png"><img src="Docs/Screenshots/app/05-system-hub.png" alt="System Hub" width="360"></a>
</p>

System Hub는 운영 설정과 진단 도구를 다섯 화면으로 나눕니다.

#### Runtime

<p align="center">
  <a href="Docs/Screenshots/app/06-runtime.png"><img src="Docs/Screenshots/app/06-runtime.png" alt="Runtime settings" width="360"></a>
</p>

최소 로그 레벨, sampling rate, 버퍼 수와 flush 주기를 바꾸고 즉시 적용합니다. 개인정보 마스킹과 persistence 허용은 원격 설정으로 완화할 수 없는 빌드 시점 경계로 표시됩니다.

```swift
let configuration = TraceRuntimeConfiguration(
    minimumLevel: minimumLevel,
    defaultPolicy: DestinationPolicy(sampleRate: sampleRate),
    logBuffering: .bounded(maxCount: bufferCount, flushEvery: flushInterval)
)

let accepted = await TraceKit.configure(configuration)
await TraceKit.flush()
```

#### Remote Config

<p align="center">
  <a href="Docs/Screenshots/app/07-remote-config.png"><img src="Docs/Screenshots/app/07-remote-config.png" alt="Remote Config" width="360"></a>
</p>

Firebase fetch 상태, 값의 출처, sampling/rate limit, 활성 destination을 보여 줍니다. `tracekit_enable_analytics`는 `firebase.analytics`와 `mixpanel.analytics`를 함께 제어합니다. 비활성 중 사용자가 바뀌거나 logout되면 재활성화 시 최신 user context를 다음 이벤트보다 먼저 동기화합니다. 원격 값이 개인정보 경계를 느슨하게 만들 수는 없습니다.

#### Storage

<p align="center">
  <a href="Docs/Screenshots/app/08-storage.png"><img src="Docs/Screenshots/app/08-storage.png" alt="Log storage" width="360"></a>
  <a href="Docs/Screenshots/app/09-log-content.png"><img src="Docs/Screenshots/app/09-log-content.png" alt="Stored log content" width="360"></a>
</p>

bounded file destination이 만든 파일을 조회하고 원문 보기, 공유, 개별/전체 삭제를 실행합니다. 외부 네트워크가 끊겨도 기기 안에 남는 운영 증거와 retention 동작을 확인할 수 있습니다.

#### Crash Lab

<p align="center">
  <a href="Docs/Screenshots/app/10-crash-lab.png"><img src="Docs/Screenshots/app/10-crash-lab.png" alt="Crash Lab" width="360"></a>
</p>

크래시 직전 로그 기록, mmap marker 복구, `fatalError`·`NSException`·force unwrap·array index 실제 크래시를 제공합니다. 실제 크래시는 앱을 종료하므로 문서 확인 중에는 “크래시 로그 기록”과 시뮬레이션부터 사용하세요.

#### Adapters & Diagnostics

<p align="center">
  <a href="Docs/Screenshots/app/11-adapters-diagnostics.png"><img src="Docs/Screenshots/app/11-adapters-diagnostics.png" alt="Adapters and diagnostics" width="360"></a>
</p>

로컬 destination, Firebase, Sentry, Mixpanel, MetricKit source의 등록 상태를 한 화면에서 확인합니다. “등록됨”은 설정 파일을 읽고 adapter를 연결했다는 뜻이며, 외부 서비스 수신 성공과는 다릅니다. 수신 여부는 아래 콘솔에서 별도로 확인합니다.

## 외부 콘솔에서 확인하기

### Firebase

<p align="center">
  <a href="Docs/Screenshots/consoles/firebase-analytics.png"><img src="Docs/Screenshots/consoles/firebase-analytics.png" alt="Firebase Analytics Realtime" width="900"></a>
</p>

Realtime에서 활성 사용자와 `FeatureLab` 화면 조회를 확인합니다. 공개 문서에서는 지도와 지명 영역을 불투명 마스킹했습니다.

- Analytics: 이벤트·화면과 parameter, 사용자 수, 실시간 흐름
- Crashlytics: non-fatal error와 실제 crash, 사용자·breadcrumb
- Performance: TraceKit span을 custom trace로 확인
- Remote Config: sampling, rate limit, destination 활성화를 앱 업데이트 없이 완화

SDK의 자동 화면 수집은 꺼 두고 `TraceKit.trackScreen`만 사용하므로 같은 화면이 자동/수동으로 중복 집계되지 않습니다.

### Sentry

<p align="center">
  <a href="Docs/Screenshots/consoles/sentry-issue.png"><img src="Docs/Screenshots/consoles/sentry-issue.png" alt="Sentry Console" width="900"></a>
</p>

캡처에서는 iPhone 17 Pro·iOS 26.5에서 Sentry SDK가 자동 감지한 App Hanging issue 1건을 확인할 수 있습니다. 이는 SDK 자체 감지 결과이며 `SentryTraceDestination`이 TraceKit error를 전달했다는 증거는 아닙니다. Adapter 경로는 Feature Lab의 typed error를 실행한 뒤 Sentry issue에서 별도로 확인합니다.

- Issue: typed error·crash를 stack trace와 함께 조사
- Breadcrumb: 오류 전후 로그 흐름 확인
- Performance: 성공·실패·취소 transaction과 span 분석
- User context: TraceKit의 정제된 식별 정보 연결

### Mixpanel

<p align="center">
  <a href="Docs/Screenshots/consoles/mixpanel-events.png"><img src="Docs/Screenshots/consoles/mixpanel-events.png" alt="Mixpanel Events" width="900"></a>
</p>

Live View에서 `feature_lab_action_tap` 1건과 `element_type=button`, Mixpanel Swift SDK 6.3.0 property를 확인했습니다. 공개 문서에서는 City·Country·Region 값을 불투명 마스킹했습니다.

이번 Quick Start의 기준은 다음과 같습니다.

| 항목 | 값 |
|---|---|
| Platform | iOS SwiftUI, client-side |
| SDK | `mixpanel-swift` 6.3.0 |
| CDP | 없음 |
| EU/EEA/UK/CH 또는 California 사용자 | 없음 — 별도 consent gate 미적용 |
| Value Moment | `feature_lab_action_tap` |
| 자동 이벤트 | 비활성 — TraceKit 수동 이벤트가 단일 입력 |
| IP 기반 위치 추론 | 초기화 직후 비활성화 (`mixpanel-swift` 6.3.0 생성 시점 제약은 아래 참고) |

| Mixpanel event | Trigger | Properties |
|---|---|---|
| `feature_lab_action_tap` | Feature Lab의 Analytics Event 실행 | `element_id`, `element_type` |
| `Screen Viewed` | `TraceKit.trackScreen` 실행 | `Screen Name`, `Screen Class`, `Previous Screen` |
| `checkout_completed` | 결제 성공 시나리오 완료 | `amount`, `currency` |
| `checkout_failed` | 결제 실패 시나리오 완료 | `reason` |
| `checkout_cancelled` | 결제 취소 시나리오 완료 | `reason` |

Mixpanel SDK를 기능 화면에서 직접 호출하지 않습니다. 초기화와 변환은 Infrastructure adapter 한 곳에만 둡니다.

```swift
Mixpanel.initialize(token: token, trackAutomaticEvents: false)

let mixpanel = MixpanelTraceDestination(
    allowedUserPropertyKeys: ["plan"]
)

builder = builder
    .addAnalyticsDestination(mixpanel)
    .addUserContextDestination(mixpanel)
```

`feature_lab_action_tap`을 누른 뒤 Live View에서 event 이름, `element_id=analytics_event`, `element_type=button`, 올바른 distinct ID를 확인합니다. 이 문서의 콘솔 화면은 실제 수신된 event를 기준으로 합니다.

## Adapter 매핑

| TraceKit semantic | Local | Firebase | Sentry | Mixpanel |
|---|---|---|---|---|
| Log | OSLog, File, Timeline | Crashlytics breadcrumb | Breadcrumb | - |
| Error | Timeline | Crashlytics | Issue | - |
| Event / Screen | Timeline | Analytics | - | Event / `Screen Viewed` |
| Span | Timeline | Performance | Transaction/Span | - |
| User context | Timeline | Crashlytics | User | Identify/People |
| Diagnostic | Timeline | SDK 자동 수집과 중복 방지 | SDK 자동 수집과 중복 방지 | - |

같은 TraceKit 이벤트가 Firebase와 Mixpanel에 각각 한 번씩 보이는 것은 의도한 fan-out입니다. 한 벤더 안에서 두 번 보이면 자동 수집이나 중복 adapter 등록을 먼저 확인하세요.

## 개인정보와 배포 경계

- sanitizer는 destination보다 먼저 실행됩니다.
- Mixpanel의 IP 기반 City·Region·Country 추론은 초기화 직후 비활성화합니다. SDK 6.3.0은 생성자 옵션이 없어 이전 실행의 pending queue가 생성 중 먼저 flush되는 경우까지 `ip=0`을 보장하지 않습니다. 엄격한 no-IP 정책에는 proxy 또는 생성자 옵션을 지원하는 SDK가 필요합니다.
- Mixpanel People property는 명시한 `plan`만 허용하며 email, 이름, 전화번호를 보내지 않습니다.
- 마스킹된 식별자는 `identify`에 사용하지 않습니다.
- 사용자 전환에서는 이전 People property를 제거하고 새 사용자를 식별합니다.
- EU/California 등 consent가 필요한 사용자가 범위에 들어오면 SDK 초기화 전 opt-in gate를 추가해야 합니다.
- Release token은 기본적으로 비어 있어 명시적으로 설정하기 전에는 Mixpanel이 비활성화됩니다.
- 배포 전 Xcode aggregate privacy report와 App Store Connect Privacy Nutrition Label에서 User ID, Device ID, Product Interaction 수집을 검토합니다.

## 검증

```bash
# Core
cd Projects/TraceKit
swift test

# Demo
cd ../TraceKitDemo
tuist install
tuist generate --no-open
xcodebuild test \
  -workspace TraceKitDemo.xcworkspace \
  -scheme TraceKitDemo \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

빌드 로그를 자동화에서 수집할 때는 파일로 redirection하고 실패한 경우에만 `error:` 주변을 확인하세요.

## 문제 해결

| 증상 | 확인할 것 |
|---|---|
| Mixpanel이 “미등록 · 설정 없음” | 파일명이 `MixpanelConfig.plist`인지, target resource에 포함됐는지, DebugToken이 비어 있지 않은지 확인 |
| Firebase가 비활성 | `GoogleService-Info.plist`의 bundle ID가 `com.tracekit.TraceKitDemo`와 일치하는지 확인 |
| Sentry가 비활성 | `Sentry.plist`의 DSN과 Debug/Release enabled 값을 확인 |
| Timeline에는 있고 외부 콘솔에는 없음 | adapter 등록 상태, Remote Config의 destination disable 목록, 외부 콘솔 시간 범위를 확인 |
| 이벤트가 두 번 보임 | Firebase 자동 화면 수집과 Mixpanel automatic events가 꺼져 있는지 확인 |
| 다른 사용자의 event가 이어짐 | 모든 logout에서 `TraceKit.setUser(id: nil)`을 호출하는지 확인 |

더 자세한 adapter 작성 원칙은 [ADAPTER_GUIDE.md](Sources/Infrastructure/ADAPTER_GUIDE.md), Core 설계는 [TraceKit Architecture Review](../../Documents/TraceKit_Architecture_Review.md)를 참고하세요.
