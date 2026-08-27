# TraceKitDemo

작성: JunyoungJung · 2026-08-25

TraceKit의 로그, 에러, 분석, 성능, 사용자 컨텍스트, 진단 채널을 한 앱에서 실행하고 결과를 확인하는 iOS 데모입니다. Core `TraceKit`은 벤더 SDK를 알지 못하며, 데모 앱의 adapter가 Firebase, Sentry, Mixpanel로 변환합니다.

> 이 문서의 앱·콘솔 이미지는 로컬 데모를 실행해 캡처한 실제 화면입니다. 프로젝트 토큰, DSN, 이메일 등 비밀정보와 개인 식별값은 포함하지 않으며, IP 기반 위치 영역은 마스킹했습니다.

## 목차

| 절 | 내용 |
|---|---|
| [한눈에 보기](#한눈에-보기) | 신호 흐름과 화면-콘솔 대응표 |
| [먼저 알아 둘 용어](#먼저-알아-둘-용어) | signal · channel · destination · adapter · Timeline · `contextID` · span · sanitizer · 제어 평면 |
| [1. 실행 준비](#1-실행-준비) | 요구사항, 프로젝트 생성, 외부 서비스 설정 |
| [2. 검증 순서](#2-검증-순서) | 한 경계씩 통과시키는 순서와 dSYM 준비 |
| [3. 앱 화면](#3-앱-화면) | [Feature Lab](#31-feature-lab) · [Live Timeline](#32-live-timeline) · [Scenarios](#33-integration-scenarios) · [UIKit](#34-uikit-interaction-demo) · [System Hub](#35-system-hub) |
| [4. 벤더 콘솔에서 확인하기](#4-벤더-콘솔에서-확인하기) | [Firebase](#firebase) · [Sentry](#sentry) · [Mixpanel](#mixpanel) |
| [5. 신호별 전송 결과 비교](#5-신호별-전송-결과-비교) | 로그 한 건이 [Timeline](#51-timeline--로컬-수신) · [Sentry·Crashlytics](#52-sentry와-crashlytics--breadcrumb로만-남는다) · [Mixpanel](#53-mixpanel--아예-받지-않는다)에서 각각 어떻게 보이는지 |
| [6. Adapter 매핑](#6-adapter-매핑) | 채널 ↔ 벤더 API 대응 |
| [7. 개인정보와 배포 경계](#7-개인정보와-배포-경계) | 마스킹·식별자·persistence 경계 |
| [8. 검증](#8-검증) | 테스트 실행 |
| [9. 문제 해결](#9-문제-해결) | 증상별 점검 순서 |

### 캡처 위치

이미지는 목적별로 폴더를 나눠 둡니다. 세로형 앱 화면은 300px, 콘솔 화면은 최대 900px로 줄여 실었습니다. 어느 이미지든 눌러서 원본 크기로 볼 수 있습니다.

| 폴더 | 담는 것 |
|---|---|
| `Docs/Screenshots/app/` | 앱 화면 |
| `Docs/Screenshots/firebase/` | Firebase Console |
| `Docs/Screenshots/sentry/` | Sentry |
| `Docs/Screenshots/mixpanel/` | Mixpanel |
| `Docs/Screenshots/consoles/` | 초기에 찍은 벤더 콘솔 개요 |
| `Docs/Screenshots/analytics-demo/` | A/B 실험과 화면 여정을 앱·콘솔에 걸쳐 추적한 결과 |
| `Docs/Screenshots/log-flow/` | 로그 한 건이 벤더별로 어디까지 가는지 |
| `Docs/Screenshots/uikit-demo/` | UIKit 상호작용 흐름 |

## 한눈에 보기

```text
Feature Lab / Scenarios / UIKit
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
| 입력, navigation, alert, error, crash | UIKit | Timeline, Firebase Analytics·Crashlytics, Sentry, Mixpanel |
| 로컬 수신 결과와 metadata | Timeline | 외부 콘솔을 열지 않아도 즉시 검증 |
| 런타임 정책, Remote Config, 파일, 크래시, adapter 상태 | System Hub | 운영 제어와 장애 복구 경계 |

### 먼저 알아 둘 용어

이 문서 전체에서 아래 일곱 개 단어를 계속 씁니다.

| 용어 | 뜻 |
|---|---|
| **signal** | 앱이 TraceKit에 넘기는 한 건의 기록. 로그 한 줄, 에러 하나, 이벤트 하나가 각각 signal이다 |
| **channel** | signal의 종류. 로그 · 에러 · 분석(이벤트와 화면) · 성능 · 사용자 컨텍스트 · 진단 여섯 가지 |
| **destination** | signal을 실제로 받아 내보내는 구현체. `OSLog`, 파일, 화면 안 Timeline이 로컬 destination이다 |
| **adapter** | 벤더 SDK로 변환하는 destination. `FirebaseAnalyticsTraceDestination`처럼 데모 앱 안에만 있다 |
| **Timeline** | 앱 안의 Live Timeline 화면. 모든 channel을 한 목록으로 모아 보여준다. 외부 콘솔을 열지 않고도 pipeline 입력이 정상인지 판별하는 곳 |
| **`contextID`** | 한 흐름을 묶어 주는 상관관계 ID. 같은 화면에서 나온 화면·로그·이벤트·span에 같은 값이 붙어 흩어진 signal을 하나로 잇는다 |
| **span** | 시작과 끝이 있는 측정 구간. `TraceKit.measure`나 `startSpan`/`endSpan`으로 만든다 |
| **sanitizer** | 이메일·카드번호처럼 민감한 문자열을 마스킹하는 단계. destination보다 **먼저** 돌기 때문에 어떤 벤더도 원본을 못 본다 |
| **제어 평면** | 앱을 다시 배포하지 않고 로그 레벨·sampling·벤더 on/off를 바꾸는 경로. signal이 나가는 길(데이터 평면)과 반대 방향이다. TraceKit에서는 `TraceConfigProvider` 슬롯 하나가 이 역할을 맡는다 |

Core `TraceKit`은 벤더 SDK를 전혀 모릅니다. 기능 코드는 `TraceKit` API만 부르고, 벤더로 보내는 일은 adapter가 혼자 합니다. 그래서 벤더를 갈아 끼워도 기능 코드는 바뀌지 않습니다.

## 1. 실행 준비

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

## 2. 검증 순서

벤더 콘솔은 데이터가 늦게 반영됩니다. Firebase·Sentry·Mixpanel부터 열어 보면 앱이 잘못 보낸 것인지 콘솔이 아직 안 그린 것인지 구분할 수 없습니다. 경계를 하나씩 통과시키면서 증거를 확보하세요.

1. 벤더 설정 파일을 전부 빼고 실행합니다. Timeline에 원하는 signal과 metadata가 뜨면 앱 코드와 pipeline은 정상입니다.
2. 벤더를 하나만 추가합니다. System Hub의 **Adapters & Diagnostics** 화면에서 그 adapter가 등록됐는지 봅니다.
3. 같은 `contextID`로 화면 → 로그 → 이벤트·에러 → span 종료를 순서대로 발생시킵니다.
4. Timeline에서 순서, 화면 이름, metadata, `contextID`가 맞는지 확인합니다. 여기까지가 콘솔을 열기 전에 끝낼 일입니다.
5. 에러와 crash를 검증하려면 먼저 그 빌드의 dSYM을 만들어 backend마다 올립니다.
6. 같은 바이너리로 signal을 다시 발생시킵니다. 그다음 각 콘솔의 조회 기간과 필터를 확인합니다.
7. Remote Config는 기본값 → fetch 상태 → 값의 출처 → TraceKit 적용 결과 순으로 봅니다.

용어를 정확히 구분해야 합니다. **“등록됨”은 adapter가 builder에 연결됐다는 뜻**이고, **“업로드 성공”은 symbol 파일이 backend에 도착했다는 뜻**입니다. 둘 다 벤더가 데이터를 받았다는 보장은 아닙니다. 실제 issue와 event까지 눈으로 확인하세요.

### dSYM을 먼저 준비하는 이유

crash를 먼저 재현하고 다시 빌드해 dSYM을 만들면 바이너리 UUID가 달라져 기존 crash를 심볼화할 수 없습니다. 이 프로젝트는 기본적으로 Release에서 `dwarf-with-dsym`, Debug에서 `dwarf`를 사용합니다. Debug Simulator로 crash backend를 검증할 때는 그 검증 빌드에만 `DEBUG_INFORMATION_FORMAT=dwarf-with-dsym`을 지정하고, 생성된 app과 dSYM을 한 쌍으로 보관하세요.

```bash
# app binary와 dSYM binary의 UUID가 완전히 같아야 합니다.
xcrun dwarfdump --uuid path/to/TraceKitDemo.app/TraceKitDemo
xcrun dwarfdump --uuid \
  path/to/TraceKitDemo.app.dSYM/Contents/Resources/DWARF/TraceKitDemo
```

Swift Debug 빌드는 `TraceKitDemo.debug.dylib`도 포함할 수 있습니다. 콘솔이 이 UUID를 누락됐다고 표시하면 app 실행 파일만 확인하지 말고 dSYM 안의 동일한 DWARF 파일까지 함께 확인합니다.

| Backend | 이 데모의 업로드 경계 | 완료 판정 |
|---|---|---|
| Firebase Crashlytics | `Project.swift`의 `Upload dSYM to Firebase Crashlytics` build phase | 같은 빌드의 issue에서 함수명이 심볼화됨 |
| Sentry | Sentry용 symbol upload를 별도로 구성해야 함 | Sentry issue에서 missing debug file 경고가 사라지고 frame이 심볼화됨 |
| Xcode Organizer·MetricKit | Archive dSYM을 보관 | 해당 UUID의 crash/diagnostic을 로컬에서 심볼화할 수 있음 |

Crashlytics 업로드 성공은 Sentry 업로드 성공이 아닙니다. 사용하는 모든 crash backend에 같은 빌드의 symbol을 각각 올린 뒤 crash를 재현하세요.

## 3. 앱 화면

> 세로형 화면은 문서 가독성을 위해 축소했습니다. 이미지를 누르면 원본 크기로 볼 수 있습니다.

### 3.1 Feature Lab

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

### 3.2 Live Timeline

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

### 3.3 Integration Scenarios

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

<p align="center">
  <a href="Docs/Screenshots/analytics-demo/02-screen-journey-timeline.png"><img src="Docs/Screenshots/analytics-demo/02-screen-journey-timeline.png" alt="Checkout screen journey in Timeline" width="360"></a>
</p>

`ProductList → Cart → Checkout → OrderComplete·PaymentError·CheckoutCancelled → IntegrationScenarios`를 모두 같은 `contextID`로 기록하면 `Previous Screen`이 한 여정으로 이어집니다. 화면 이름은 분석용 semantic 이름이지만 실제 SwiftUI 타입은 계속 `IntegrationScenariosView`이므로 `screenClass`도 그 값을 유지합니다. 분석 단계를 표현하려고 존재하지 않는 Swift 타입 이름을 만들지 마세요.

### 3.4 UIKit Interaction Demo

<p align="center">
  <a href="Docs/Screenshots/uikit-demo/01-uikit-demo-input.png"><img src="Docs/Screenshots/uikit-demo/01-uikit-demo-input.png" alt="UIKit demo input and actions" width="280"></a>
  <a href="Docs/Screenshots/uikit-demo/02-uikit-navigation-detail.png"><img src="Docs/Screenshots/uikit-demo/02-uikit-navigation-detail.png" alt="UIKit navigation detail" width="280"></a>
  <a href="Docs/Screenshots/uikit-demo/03-uikit-alert.png"><img src="Docs/Screenshots/uikit-demo/03-uikit-alert.png" alt="UIKit alert" width="280"></a>
</p>

네 번째 `UIKit` 탭은 SwiftUI `TabView` 안에 `UIViewControllerRepresentable`로 `UINavigationController` 전체를 넣습니다. 상세 이동은 UIKit navigation subtree가 소유하므로 SwiftUI `NavigationStack`과 back stack을 섞지 않습니다.

```swift
struct UIKitDemoView: UIViewControllerRepresentable {
    @Environment(\.traceContextID) private var contextID
    let onShowTimeline: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let model = UIKitDemoModel(contextID: contextID)
        let root = UIKitDemoViewController(model: model, onShowTimeline: onShowTimeline)
        return UINavigationController(rootViewController: root)
    }

    func updateUIViewController(
        _ navigationController: UINavigationController,
        context: Context
    ) {
        let root = navigationController.viewControllers.first as? UIKitDemoViewController
        root?.update(contextID: contextID, onShowTimeline: onShowTimeline)
        (navigationController.topViewController as? UIKitDemoDetailViewController)?
            .contextDidUpdate()
    }
}
```

`contextID`는 첫 프레임에 아직 없을 수 있습니다. root와 detail controller는 실제로 보이는 appearance마다 한 번만 화면을 기록하고, context가 늦게 도착하면 현재 화면을 다시 확인해 누락을 막습니다. 한 동작에서 log·event·error를 보낼 때는 entry 시점의 `contextID`를 복사해 actor suspension 사이에 서로 다른 context가 섞이지 않게 합니다.

#### 동작과 확인 위치

| UIKit 동작 | TraceKit signal | Timeline | Monitoring 콘솔 | 제품 분석 콘솔 |
|---|---|---|---|---|
| 입력 제출 | log + `uikit_input_submitted` | `character_count`, `element_type` | 뒤따르는 issue의 breadcrumb | Firebase Analytics, Mixpanel Events |
| 상세 push/pop | log + `uikit_detail_tap` + screen | `UIKitDemo → UIKitDemoDetail → UIKitDemo` | navigation log는 breadcrumb | `Screen Viewed`, `screen_view`, Flows |
| alert 표시·응답 | log + `uikit_alert_presented` + `uikit_alert_action` | `alert_id`, `action` 순서 | 뒤따르는 issue의 breadcrumb | Firebase Analytics, Mixpanel Events |
| Typed Error | log + `uikit_error_generated` + error | breadcrumb 직후 typed error | Crashlytics non-fatal, Sentry issue | Firebase Analytics, Mixpanel Events |
| 안전한 simulation | log + `uikit_crash_simulated` + error + crash marker | 앱 종료 없이 전체 순서 | Crashlytics non-fatal, Sentry issue | 결정적으로 확인 가능한 crash demo event |
| 실제 crash | fatal log + `uikit_crash_requested` + `fatalError` | 종료 전까지의 signal | Crashlytics·Sentry crash | 종료 직전 event는 best-effort |
| 타임라인 열기 | log + `uikit_timeline_tap` + screen | event 뒤 `LiveTimeline` 진입 | breadcrumb | Firebase Analytics, Mixpanel Events |

<p align="center">
  <a href="Docs/Screenshots/uikit-demo/04-timeline-signals.png"><img src="Docs/Screenshots/uikit-demo/04-timeline-signals.png" alt="UIKit demo signals in TraceKit Timeline" width="360"></a>
</p>

위 Timeline 캡처는 같은 `contextID`에서 안전한 crash simulation을 실행한 결과입니다. `uikit_crash_simulated`, `UIKitDemoError.simulatedCrash`, crash marker용 fatal log와 `UIKitDemo → LiveTimeline` 화면 이동을 앱 종료 없이 반복 검증할 수 있습니다.

#### 사용자 입력을 안전하게 기록하기

입력 원문은 log message, event property, error payload 어디에도 넣지 않습니다. 공백을 제거한 뒤 비어 있으면 signal을 만들지 않고, 유효하면 글자 수만 기록합니다.

```swift
let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
guard !trimmedInput.isEmpty else { return .empty }

await TraceKit.track(
    "uikit_input_submitted",
    contextID: contextID,
    properties: [
        "character_count": .int(trimmedInput.count),
        "element_type": .string("text_field"),
    ]
)
```

`TracePrivacyPolicy`가 metadata를 정제하더라도 원본 `Error.localizedDescription`과 `NSError.userInfo`까지 대신 안전하게 만들어 주지는 않습니다. 사용자 입력으로 error message를 조합하지 말고 `UIKitDemoError`처럼 고정된 typed error와 allowlist metadata를 사용하세요.

#### 웹 콘솔에서 확인하기

2026년 8월 26일 KST 실측에서 Mixpanel **Data → Events**의 검색창에 `uikit`을 입력했을 때 다음 7종 이벤트가 같은 익명 `distinct_id`로 확인됐습니다. 캡처의 `22 matches`는 같은 데모를 반복 실행한 누적 결과입니다.

```text
uikit_input_submitted → uikit_detail_tap
→ uikit_alert_presented → uikit_alert_action
→ uikit_error_generated → uikit_crash_simulated
→ uikit_timeline_tap
```

##### Firebase Analytics — event와 parameter 확인

<p align="center">
  <a href="Docs/Screenshots/uikit-demo/05-firebase-uikit-events.png"><img src="Docs/Screenshots/uikit-demo/05-firebase-uikit-events.png" alt="Firebase DebugView showing UIKit demo event and parameters" width="900"></a>
</p>

Debug 실행 인자에 `-FIRDebugEnabled`를 추가하고 **Analytics → DebugView**를 엽니다. 위 실측 화면에서는 `uikit_error_generated`를 선택해 `error_kind=generated`를 확인했고, 같은 시간대의 `uikit_alert_action`도 인기 이벤트에 표시됐습니다. DebugView는 개발 기기의 near-real-time 수신과 parameter 값을 확인하는 화면이며 production 집계나 Crashlytics 수신 증거는 아닙니다. 화면 조회수는 Realtime의 **페이지 제목 및 화면 이름**, 장기 집계는 GA4의 Events·Pages and screens에서 별도로 확인합니다.

##### Sentry — typed error와 직전 breadcrumb 확인

<p align="center">
  <a href="Docs/Screenshots/uikit-demo/06-sentry-uikit-issues.png"><img src="Docs/Screenshots/uikit-demo/06-sentry-uikit-issues.png" alt="Sentry UIKitDemoError breadcrumbs for safe crash simulation" width="900"></a>
</p>

**Issues**에서 `UIKitDemoError`를 검색합니다. 같은 실측 세션의 Issues 목록에서 `generated (Code: 0)`과 `simulatedCrash (Code: 1)`이 별도 non-fatal issue로 수신된 것을 확인했고, 위 이미지는 `simulatedCrash` detail입니다. Breadcrumbs에는 안전한 simulation의 `terminates_app=false`와 그보다 먼저 실행한 `uikit_error_generated` 직전 warning log의 `error_kind=generated`가 시간순으로 남아 있습니다. SDK network breadcrumb가 사이에 들어올 수 있으므로 벤더 간 행 번호가 아니라 UIKit category, timestamp, metadata로 순서를 맞춥니다. `simulatedCrash`는 앱을 종료하지 않으므로 native crash나 dSYM symbolication 성공 증거가 아닙니다.

##### Mixpanel — 원시 product event와 property 확인

<p align="center">
  <a href="Docs/Screenshots/uikit-demo/07-mixpanel-uikit-events.png"><img src="Docs/Screenshots/uikit-demo/07-mixpanel-uikit-events.png" alt="Mixpanel UIKit demo events and custom properties" width="900"></a>
</p>

**Data → Events**에서 `uikit`을 검색하면 종료 없이 실행한 7종 event를 같은 익명 사용자 흐름으로 확인할 수 있습니다. 위 실측 화면은 `uikit_crash_simulated`의 **Your Properties**를 펼쳐 `screen=UIKitDemo`, `terminates_app=false`를 확인한 결과이며, 문서 캡처에서는 `distinct_id`와 지역 열을 숨겼습니다. 이 event는 product analytics signal일 뿐 error payload나 stack trace가 아닙니다. 화면별 횟수는 **Insights**에서 `Screen Viewed`를 `Screen Name`으로 breakdown하고, 여정은 **Flows**에서 `Screen Viewed`를 `Screen Name`으로 expand해 `UIKitDemo ↔ UIKitDemoDetail` 순서를 확인합니다.

한 번의 UIKit 동작에서 제품 분석과 monitoring이 함께 보이는 이유는 analytics event와 typed error를 별도 channel로 연속 기록하기 때문입니다.

```swift
await recordInteraction(
    level: .warning,
    message: "UIKit typed error 생성 직전",
    event: "uikit_error_generated",
    properties: ["error_kind": .string("generated")],
    contextID: contextID
)
await TraceKit.record(
    UIKitDemoError.generated,
    severity: .error,
    category: "UIKitDemo",
    contextID: contextID,
    metadata: ["source": .string("error_button")]
)
```

Firebase Analytics와 Mixpanel은 앞의 `TraceKit.track`을 제품 event로 받고, Sentry와 Crashlytics는 뒤의 `TraceKit.record`를 non-fatal error로 받습니다. Crashlytics는 **Crashlytics → Issues**에서 non-fatal과 crash를 나누고 event detail의 Logs에서 직전 breadcrumb를 확인합니다. log만 전송하면 독립 issue가 생기지 않습니다.

실제 crash는 switch를 켠 뒤 destructive alert에서 다시 확인해야만 실행됩니다. 먼저 같은 빌드의 dSYM을 Firebase와 Sentry에 각각 업로드하세요. `TraceKit.flush()`는 TraceKit lane을 비우지만 Firebase Analytics·Mixpanel SDK 내부 network queue의 전송 완료를 보장하지 않으므로 `uikit_crash_requested`의 콘솔 도착을 실제 crash 성공 판정으로 사용하지 않습니다. 제품 분석의 결정적 검증은 앱이 종료되지 않는 `uikit_crash_simulated`, 실제 crash 판정은 Crashlytics·Sentry의 심볼화된 issue를 사용합니다.

### 3.5 System Hub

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

#### Firebase Console의 실제 Remote Config A/B 실험

<p align="center">
  <a href="Docs/Screenshots/analytics-demo/06-firebase-ab-experiment.png"><img src="Docs/Screenshots/analytics-demo/06-firebase-ab-experiment.png" alt="Firebase Remote Config에서 실행 중인 TraceKitDemo CTA A/B 실험" width="900"></a>
</p>

2026-08-26에 Firebase 프로젝트 `tracekit-a6648`에서 아래 실험을 실제로 시작했습니다. 실험을 시작하면서 Remote Config가 다시 게시되어 현재 구성은 **버전 14**입니다.

| Console 항목 | 실제 설정 |
|---|---|
| 실험 이름 | `TraceKitDemo CTA A/B` |
| 대상 앱/조건 | `com.tracekit.TraceKitDemo` / `TraceKitDemo iOS` |
| Parameter | `tracekit_demo_variant` |
| 기준/변형 | `baseline` / `variant_a` |
| 배분 | 대상 노출 100%, 기준·Variant A 50:50 |
| 활성화 event | 없음 |
| 기본 목표 | `demo_experiment_conversion` |
| 상태 | 실행 중, 실험 데이터 수신 대기 중 |
| 실행 기간 | 2026-08-26 ~ 2026-11-24(90일) |

<p align="center">
  <a href="Docs/Screenshots/analytics-demo/07-firebase-ab-app-result.png"><img src="Docs/Screenshots/analytics-demo/07-firebase-ab-app-result.png" alt="Firebase Remote Config에서 Baseline을 받은 TraceKitDemo" width="360"></a>
</p>

앱은 `시스템 → Remote Config → 지금 Fetch`에서 활성값과 출처를 확인합니다. 위 캡처는 실제 Remote 값으로 `Baseline`을 받은 뒤 전환 event 전송을 요청한 상태입니다. 앱이 난수로 variant를 정하지 않으며 Firebase가 Firebase Installation ID를 기준으로 배정합니다. 허용하지 않은 원격값은 앱에서 안전하게 `baseline`으로 처리합니다.

| 앱 계측 항목 | 값 |
|---|---|
| 노출 event | `demo_experiment_exposure` |
| 전환 event | `demo_experiment_conversion` |
| 공통 property | `experiment_id=remote_config_demo`, `variant_id=<활성 variant>` |

기능 화면에서는 Firebase SDK를 직접 호출하지 않고 TraceKit의 analytics 채널만 사용합니다.

```swift
let signal = currentConfig.demoExperimentSignal(for: action)

await TraceKit.track(
    signal.name,
    contextID: contextID,
    properties: signal.properties
)
```

여기서 역할을 혼동하지 않아야 합니다.

- Remote Config의 fetch/activate와 Firebase Installation ID가 **실험 배정**을 담당합니다. `variant_id` property가 배정을 결정하지 않습니다.
- `demo_experiment_exposure`는 앱이 노출 시점을 명시적으로 남기는 제품 분석 event입니다. Firebase 실험 배정을 대신하지 않습니다.
- `demo_experiment_conversion`은 Firebase A/B Testing의 기본 목표이므로 Analytics가 이 event를 수신해야 결과 표에 반영됩니다.
- 앱의 “전송 요청됨”과 Timeline 항목은 TraceKit 호출 증거입니다. Firebase 수신 성공은 `-FIRDebugEnabled`로 실행한 Analytics DebugView 또는 실험 결과의 사용자 수로 별도 확인합니다.

현재 콘솔은 실험을 시작했지만 아직 `실험 데이터 수신 대기 중`이고 사용자 수가 0입니다. 이번 시뮬레이터 실행에서는 Firebase adapter가 노출·전환 event를 받는 것까지 확인했지만 DebugView가 `디버그 기기 0`을 유지했으므로 Analytics 수신 성공이나 전환 집계를 주장하지 않습니다. Console 집계는 즉시 반영된다고 가정하지 말고 다음 순서로 검증하세요.

1. Firebase Console의 `Remote Config → 매개변수`에서 구성 버전과 `tracekit_demo_variant` 게시 상태를 확인합니다.
2. 앱에서 `지금 Fetch` 후 `최근 결과=성공`, `값 출처=Remote`, 활성 variant를 함께 확인합니다.
3. `노출 이벤트 전송`과 `전환 이벤트 전송`을 실행하고 TraceKit Timeline에서 두 event와 `variant_id`를 확인합니다.
4. Analytics DebugView에서 같은 두 event와 parameter가 보이는지 확인한 뒤, A/B Testing의 사용자 수와 목표 결과가 갱신되는지 확인합니다.

현재 잠금된 Firebase iOS SDK는 11.15.0입니다. 실시간 listener가 있더라도 fetch cache, 게시 여부, Installation 단위 배정 때문에 UI가 즉시 바뀐다고 가정하지 마세요.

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

## 4. 벤더 콘솔에서 확인하기

세 벤더가 받는 채널이 다릅니다. 어떤 콘솔에서 무엇을 확인해야 하는지 먼저 정리합니다.

| 채널 | Firebase | Sentry | Mixpanel |
|---|---|---|---|
| 로그 | Crashlytics breadcrumb | Issue breadcrumb | 라우팅하지 않음 |
| 에러 | Crashlytics non-fatal | Issues | 라우팅하지 않음 |
| 이벤트·화면 | Analytics | 라우팅하지 않음 | Events · Insights · Flows |
| 성능 | Performance 커스텀 trace | Traces transaction | 라우팅하지 않음 |
| 사용자 | Crashlytics 사용자 ID·키 | Issue user context | Users 프로필 |
| 제어 평면 | Remote Config · A/B Testing | 없음 | Feature Flags |

TraceKit 호출 한 번이 여러 벤더로 나가는 것은 의도한 fan-out입니다. **한 벤더 안에서 같은 신호가 두 번 보이면** 자동 수집이나 중복 adapter 등록을 먼저 확인하세요.

### Firebase

데모가 링크한 Firebase 제품은 Analytics · Crashlytics · Performance · Remote Config 네 개입니다(`Project.swift`). 아래 캡처는 모두 같은 시뮬레이터 실행에서 나온 실제 수신 결과이며, 각 콘솔 화면을 어떤 순서와 필터로 재현하는지는 [FIREBASE_CAPTURE_CHECKLIST.md](Docs/FIREBASE_CAPTURE_CHECKLIST.md)에 정리했습니다.

SDK의 자동 화면 수집은 꺼 두고 `TraceKit.trackScreen`만 사용하므로 같은 화면이 자동/수동으로 중복 집계되지 않습니다.

#### Analytics — 이벤트와 parameter

<p align="center">
  <a href="Docs/Screenshots/firebase/01-debugview-event-stream.png"><img src="Docs/Screenshots/firebase/01-debugview-event-stream.png" alt="Firebase DebugView event stream" width="900"></a>
</p>

`-FIRDebugEnabled`로 실행하면 DebugView에서 이벤트가 수 초 안에 보입니다. 이 캡처의 `feature_lab_action_tap`, `uikit_alert_presented`는 모두 `TraceKit.track` 호출에서 나온 것입니다.

<p align="center">
  <a href="Docs/Screenshots/firebase/02-debugview-event-parameters.png"><img src="Docs/Screenshots/firebase/02-debugview-event-parameters.png" alt="Firebase DebugView event parameters" width="900"></a>
</p>

이벤트를 펼치면 `TraceEvent.properties`가 GA parameter로 변환된 결과를 확인할 수 있습니다. `alert_id = demo_confirmation`은 `UIKitDemoModel.recordAlertPresented()`가 보낸 값이고, `firebase_screen`·`firebase_screen_class`는 직전 `trackScreen` 결과입니다.

> 상단 `디버그 기기` 카운터가 0으로 표시되어도 스트림에 데이터가 흐르면 수신은 정상입니다. 이 값만 보고 실패로 판단하지 마세요.

#### Analytics — 화면 여정과 실시간 집계

<p align="center">
  <a href="Docs/Screenshots/firebase/04-realtime-events-and-screens.png"><img src="Docs/Screenshots/firebase/04-realtime-events-and-screens.png" alt="Firebase Realtime screens and events" width="900"></a>
</p>

Realtime의 `페이지 제목 및 화면 이름별 조회수`에 `FeatureLab`, `IntegrationScenarios`, `Cart`, `Checkout`, `ProductList`, `CheckoutCancelled`, `UIKitDemo`가 나타납니다. 자동 수집을 껐으므로 이 목록은 전부 `TraceKit.trackScreen` 호출에서 나온 것입니다. 같은 화면의 `이벤트 이름별 이벤트 수` 카드에서 `checkout_completed`와 `checkout_cancelled`가 시나리오 실행과 1:1로 대응하는지 확인합니다.

#### Crashlytics — 타입별로 갈리는 non-fatal error

<p align="center">
  <a href="Docs/Screenshots/firebase/05-crashlytics-nonfatal-issues.png"><img src="Docs/Screenshots/firebase/05-crashlytics-nonfatal-issues.png" alt="Crashlytics non-fatal issues grouped by error type" width="900"></a>
</p>

`FeatureLabDemoError`와 `PaymentScenarioError`가 **별개 issue로 분리**됩니다. `FirebaseCrashlyticsTraceDestination`이 에러를 `NSError(domain:code:)`로 재합성하지 않고 원본 동적 타입 그대로 `record(error:)`에 넘기기 때문입니다. 재합성하면 domain과 code가 고정되어 모든 에러가 한두 개 issue로 뭉개집니다.

목록을 보려면 `필터링 → 이벤트 유형`을 `심각하지 않음`으로 바꿔야 합니다. 기본값은 `비정상 종료`입니다.

#### Crashlytics — breadcrumb과 커스텀 키

<p align="center">
  <a href="Docs/Screenshots/firebase/06-crashlytics-breadcrumb-logs.png"><img src="Docs/Screenshots/firebase/06-crashlytics-breadcrumb-logs.png" alt="Crashlytics logs and breadcrumbs" width="900"></a>
  <a href="Docs/Screenshots/firebase/07-crashlytics-keys.png"><img src="Docs/Screenshots/firebase/07-crashlytics-keys.png" alt="Crashlytics custom keys" width="900"></a>
</p>

이슈 상세의 `로그 및 탐색경로`에는 에러 직전의 TraceKit 로그가 `[INFO] [카테고리] 메시지` 형태로 남고 Analytics 이벤트도 같은 목록에 섞여 표시됩니다. `키` 탭에는 `TraceError.metadata`(`flow`)와 어댑터가 붙인 진단 정보(`screen`, `trace_category`, `trace_context_id`, `trace_severity`, `nserror-domain`)가 들어갑니다.

`trace_location`은 마스킹했습니다. 이 값의 출처는 `TraceKit`의 `#fileID` 기본 인자이며, 이전에는 `#file`을 써서 개발 머신의 절대 경로가 그대로 전송됐습니다.

#### Crashlytics — 실제 crash와 dSYM

<p align="center">
  <a href="Docs/Screenshots/firebase/12b-crashlytics-fatal-stacktrace.png"><img src="Docs/Screenshots/firebase/12b-crashlytics-fatal-stacktrace.png" alt="Symbolicated crash stack trace" width="900"></a>
</p>

dSYM을 올린 뒤 같은 바이너리로 crash를 재현하면 프레임 1이 `CrashDemoViewModel.swift:178` / `CrashDemoViewModel.triggerRealCrash(contextID:)`로 심볼화됩니다. 이 줄이 `fatalError` 호출 지점입니다.

Debug 빌드에서는 앱 코드가 `TraceKitDemo.debug.dylib`에 들어가므로 **issue 제목이 `__debug_main_executable_dylib_entry_point`(SIGTRAP)로 잡힙니다.** 함수 이름이 아니라고 심볼화 실패로 판단하지 말고 `스택 추적`의 프레임 1을 확인하세요.

<p align="center">
  <a href="Docs/Screenshots/firebase/13-crashlytics-dsym-status.png"><img src="Docs/Screenshots/firebase/13-crashlytics-dsym-status.png" alt="Crashlytics dSYM upload status" width="900"></a>
</p>

이 프로젝트의 기본 Debug 설정은 `DEBUG_INFORMATION_FORMAT=dwarf`라서 dSYM이 생성되지 않습니다. 검증 빌드에만 설정을 덮어쓰고 업로드하세요.

```bash
xcodebuild -workspace TraceKitDemo.xcworkspace -scheme TraceKitDemo \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath <경로> DEBUG_INFORMATION_FORMAT=dwarf-with-dsym build

./Tuist/.build/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols \
  -gsp Resources/GoogleService-Info.plist -p ios \
  <경로>/Build/Products/Debug-iphonesimulator/TraceKitDemo.app.dSYM
```

Swift Debug 빌드의 dSYM에는 UUID가 두 개(앱 실행 파일과 debug dylib) 들어 있고 `upload-symbols`가 둘 다 올립니다. 실제 crash를 심볼화하는 쪽은 **debug dylib의 UUID**입니다. 캡처의 `누락(필수)` 5건은 dSYM 없이 `dwarf`로 빌드한 과거 바이너리라 되살릴 수 없습니다. crash를 먼저 내고 나중에 빌드하면 이렇게 됩니다.

#### Performance — span이 실제 duration으로 기록되는지

<p align="center">
  <a href="Docs/Screenshots/firebase/14-performance-custom-traces.png"><img src="Docs/Screenshots/firebase/14-performance-custom-traces.png" alt="Firebase Performance custom traces" width="900"></a>
</p>

`커스텀 trace` 탭에서 `demo_checkout_success`(2.38초), `demo_checkout_cancellation`(2.14초), `demo_checkout_paymentFailure`(2.10초), `feature_lab_measure_failure`(22밀리초), `feature_lab_manual_span`(8밀리초)을 확인합니다.

**duration이 0ms가 아닌 것이 이 캡처의 핵심입니다.** `FirebasePerformanceTraceDestination`은 `spanStarted`에서 native `Trace`를 열고 `spanEnded`에서 정확히 한 번 닫습니다. 완료 로그를 정규식으로 되짚어 `startTrace()` 직후 `stop()`을 부르는 구현은 항상 ~0ms를 기록합니다.

#### Performance — 세 벤더로 나가는 전송

<p align="center">
  <a href="Docs/Screenshots/firebase/17-performance-network-requests.png"><img src="Docs/Screenshots/firebase/17-performance-network-requests.png" alt="Firebase Performance network requests" width="900"></a>
</p>

SDK가 자동 계측한 `네트워크 요청` 탭에 `app-analytics-services.com`, `firebaseremoteconfig.googleapis.com`, `crashlyticsreports-pa.googleapis.com`, `api.mixpanel.com`, `*.ingest.us.sentry.io`가 함께 나타납니다. 한 번의 TraceKit 호출이 세 벤더로 fan-out된다는 것을 앱 코드 없이 확인할 수 있습니다. Sentry DSN의 조직 ID는 마스킹했습니다.

#### Remote Config — 게시한 매개변수

<p align="center">
  <a href="Docs/Screenshots/firebase/08-remoteconfig-parameters.png"><img src="Docs/Screenshots/firebase/08-remoteconfig-parameters.png" alt="Remote Config parameters" width="900"></a>
</p>

게시된 매개변수는 7개입니다. `FirebaseRemoteConfigProvider`가 읽는 `tracekit_rate_limit_per_minute`는 콘솔에 아직 등록되지 않아 항상 기준값으로 떨어집니다. 게시자 이름 열은 마스킹했습니다.

`tracekit_enable_sanitizer`는 콘솔에 값이 있어도 **무시됩니다.** 개인정보 경계는 빌더에서 고정되며 원격으로 완화할 수 없습니다.

### Sentry

TraceKit의 **네 채널을 모두 받는 유일한 벤더**입니다. `SentryTraceDestination`이 `TraceLogDestination`·`TraceErrorDestination`·`TracePerformanceDestination`·`TraceUserContextDestination`을 함께 채택합니다.

| 채널 | 호출하는 Sentry API |
|---|---|
| 로그 | `SentrySDK.addBreadcrumb` (`TraceLevel` → `SentryLevel` 매핑) |
| 에러 | `SentrySDK.capture(error:)` + scope |
| 성능 | `SentrySDK.startTransaction` → `finish(status:)` |
| 사용자 | `SentrySDK.setUser` |

#### Issues — 타입과 case까지 갈리는 그루핑

<p align="center">
  <a href="Docs/Screenshots/sentry/01-issue-list.png"><img src="Docs/Screenshots/sentry/01-issue-list.png" alt="Sentry issue list grouped by error type and case" width="900"></a>
</p>

`TraceKitDemo.UIKitDemoError`가 `generated (Code: 0)`과 `simulatedCrash (Code: 1)`로 **서로 다른 issue**가 됩니다. 같은 error 타입이라도 case가 다르면 갈립니다. Firebase Crashlytics는 타입 단위까지만 나뉘므로(`05-crashlytics-nonfatal-issues.png` 참고) 같은 신호를 두 벤더가 다른 입도로 묶는다는 것을 여기서 확인할 수 있습니다.

목록의 성격을 구분해서 읽어야 합니다.

| Issue | 출처 |
|---|---|
| `EXC_BREAKPOINT` — `CrashDemoViewModel.swift:178: Fatal error` | Crash Lab의 실제 `fatalError`. `Unhandled` |
| `TraceKitDemo.FeatureLabDemoError` · `PaymentScenarioError` · `UIKitDemoError` | `SentryTraceDestination`이 보낸 TraceKit error |
| `App Hanging` | **Sentry SDK 자체 감지.** adapter 산물이 아님 |

adapter가 보낸 issue와 SDK가 스스로 감지한 issue를 섞어 읽지 않으려면 error type, category, `trace_context_id`를 함께 확인하세요.

#### 이슈 상세 — 사용자 컨텍스트와 태그

<p align="center">
  <a href="Docs/Screenshots/sentry/02-issue-detail-user-and-tags.png"><img src="Docs/Screenshots/sentry/02-issue-detail-user-and-tags.png" alt="Sentry issue detail with user context and tags" width="900"></a>
</p>

이벤트 헤더의 `demo-user`가 `TraceKit.setUser(id:)` → `SentrySDK.setUser` 경로의 결과입니다. `device`·`os`·`release`·`environment` 분포와 `Jump to: Highlights / Stack Trace / Breadcrumbs / Trace / Tags / Context` 앵커도 함께 확인할 수 있습니다.

[![Sentry adapter typed error and TraceKit breadcrumb](Docs/Screenshots/analytics-demo/03-sentry-adapter-breadcrumb.png)](Docs/Screenshots/analytics-demo/03-sentry-adapter-breadcrumb.png)

위 화면은 같은 issue의 breadcrumb에서 직전 `Feature Lab INFO 로그`와 `action_id=logInfo`를 확인한 결과입니다. Sentry SDK는 URLSession 요청도 자동으로 breadcrumb에 남기므로 목록에 HTTP 항목이 섞입니다. TraceKit 로그만 보려면 breadcrumb category로 걸러 보세요.

#### Traces — span이 transaction으로

<p align="center">
  <a href="Docs/Screenshots/sentry/03-traces-spans.png"><img src="Docs/Screenshots/sentry/03-traces-spans.png" alt="Sentry traces showing TraceKit spans as transactions" width="900"></a>
</p>

`Explore → Traces`에서 TraceKit span이 transaction으로 들어온 것을 확인합니다.

| Span | Sentry duration | Firebase Performance duration |
|---|---|---|
| `demo_checkout_success` | 2.38s | 2.38초 |
| `demo_checkout_cancellation` | 2.04s | 2.14초 |
| `demo_checkout_paymentFailure` | 2.03s | 2.10초 |
| `feature_lab_manual_span` | 2.51ms | 8밀리초 |

**같은 span이 두 벤더에서 비슷한 duration으로 잡힙니다.** 값이 완전히 같지 않은 것은 두 콘솔의 집계 구간과 표본이 다르기 때문이고, 어느 한쪽이 ~0ms로 붕괴하지 않는다는 것이 확인 대상입니다. 성공·실패·취소는 `finish(status:)`로 상태가 구분됩니다.

### Mixpanel

제품 분석 담당입니다. `MixpanelTraceDestination`은 `TraceAnalyticsDestination`과 `TraceUserContextDestination`만 채택하므로 **로그와 에러는 Mixpanel로 가지 않습니다.**

| 채널 | 호출하는 Mixpanel API |
|---|---|
| 이벤트 | `track(event:properties:)` |
| 화면 | `track(event: "Screen Viewed", …)` |
| 사용자 | `identify` · `people.set` · `people.unset` · `reset` |

데이터 평면은 여기까지입니다. Mixpanel은 제어 평면도 제공하는데, 그쪽은 destination이 아니라 [Feature Flags](#feature-flags--제어-평면-슬롯의-두-번째-구현) 절에서 다룹니다.

#### Events — 수신 확인과 속성

<p align="center">
  <a href="Docs/Screenshots/mixpanel/01-events-stream.png"><img src="Docs/Screenshots/mixpanel/01-events-stream.png" alt="Mixpanel event stream" width="900"></a>
</p>

`Data → Events`에서 `uikit_timeline_tap`, `uikit_alert_action`, `uikit_alert_presented`, `uikit_detail_tap`, `checkout_cancelled`, `Screen Viewed`가 시간순으로 들어옵니다. 이 화면이 앱 → TraceKit → adapter → Mixpanel 수집 API까지 연결됐는지 판정하는 첫 지점입니다.

<p align="center">
  <a href="Docs/Screenshots/mixpanel/02-event-properties.png"><img src="Docs/Screenshots/mixpanel/02-event-properties.png" alt="Mixpanel event custom properties" width="900"></a>
</p>

이벤트를 펼치고 `Your Properties` 탭을 보면 SDK 기본 property를 걷어내고 TraceKit이 보낸 값만 남습니다. `checkout_cancelled`의 `reason: user_cancelled`, `screen: CheckoutCancelled`가 그것입니다.

#### 사용자 프로필 — identify와 people.set

<p align="center">
  <a href="Docs/Screenshots/mixpanel/03-user-profile-identity.png"><img src="Docs/Screenshots/mixpanel/03-user-profile-identity.png" alt="Mixpanel user profile with identity and profile properties" width="900"></a>
</p>

`Data → Users`의 프로필에서 Distinct ID가 `demo-user`이고 프로필 속성에 `plan: demo`가 붙은 것을 확인합니다. 앞의 것이 `identify`, 뒤의 것이 `people.set` 결과입니다. `allowedUserPropertyKeys`에 없는 키는 올라가지 않습니다.

adapter는 계정 전환 시 `reset → identify`, logout 시 `reset` 순서를 보장합니다. 순서가 어긋나면 이전 사용자의 이벤트가 새 distinct ID에 붙습니다. IP 기반 위치는 이 캡처에서 마스킹했습니다.

#### Live View 개요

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
| `uikit_input_submitted` | UIKit 입력 제출 | `character_count`, `element_type` |
| `uikit_detail_tap` | UIKit 상세 push | `destination`, `element_type` |
| `uikit_alert_presented`·`uikit_alert_action` | alert 표시·응답 | `alert_id`, `action` |
| `uikit_error_generated` | typed error 실행 | `error_kind` |
| `uikit_crash_simulated` | 안전한 crash simulation | `terminates_app=false` |
| `uikit_crash_requested` | 실제 crash 최종 확인 | `terminates_app=true`, best-effort |
| `uikit_timeline_tap` | UIKit에서 Timeline 열기 | `element_type` |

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

아래 네 절은 콘솔에서 같은 결과를 직접 재현하는 절차입니다. 앞의 캡처가 어떤 설정에서 나온 것인지 확인할 때 보세요.

#### 1. 원시 이벤트 수신 확인: Events

**Data → Events**에서 `Screen Viewed`가 들어오는지부터 봅니다([앞의 캡처](#events--수신-확인과-속성)). 앱 → TraceKit → adapter → Mixpanel 수집 API가 이어졌는지 판정하는 단계입니다.

이벤트가 없으면 Insights나 Flows 설정을 만지지 마세요. Timeline, Adapters & Diagnostics, Remote Config의 `mixpanel.analytics` 활성 상태를 먼저 확인해야 합니다.

#### 2. 화면별 열람 횟수: Insights

<p align="center">
  <a href="Docs/Screenshots/mixpanel/04-insights-screen-views.png"><img src="Docs/Screenshots/mixpanel/04-insights-screen-views.png" alt="Mixpanel Insights screen view counts by Screen Name" width="900"></a>
</p>

화면 12개가 모두 잡혔습니다. `FeatureLab` 54건이 가장 많고, `Cart`·`Checkout`·`ProductList`가 나란히 9건입니다. 세 화면이 같은 숫자인 것은 결제 시나리오를 세 번 돌렸고 그 안에서 세 화면을 각각 한 번씩 지나기 때문입니다. `OrderComplete`·`CheckoutCancelled`·`PaymentError`가 각각 3건인 것도 성공·취소·실패 시나리오를 한 번씩 실행한 결과와 맞습니다.

설정은 이렇게 합니다.

1. **Create New → Insights**를 엽니다.
2. Metric으로 **Screen Viewed**를 고릅니다.
3. 측정 단위를 **Total Events**로 바꿉니다. 기본값은 `Unique Users`인데 데모는 사용자가 한 명뿐이라 전부 1로 깔립니다.
4. **Breakdown → Screen Name**을 추가합니다.
5. 시각화를 **Bar**로 바꿉니다. 정확한 숫자만 필요하면 **Table**도 됩니다.
6. 기간은 **7D**로 둡니다. `Today`는 프로젝트 타임존 기준이라 KST 오늘 실행분이 0건으로 보일 수 있습니다.

캡처에서는 총 69건이 수집됐고 `FeatureLab` 27건, `IntegrationScenarios` 10건, `ProductList`·`Cart`·`Checkout` 각 6건 등으로 분리됐습니다. **Total Events는 화면 노출 횟수**이므로 같은 사용자의 반복 진입도 모두 셉니다. 화면을 본 사람 수가 필요하면 metric을 **Unique Users**로 바꿔야 합니다.

> Mixpanel의 `Today`는 프로젝트 timezone 기준입니다. 이 캡처는 2026년 8월 26일 KST에 실행했지만 콘솔에는 2026년 8월 25일 PDT로 표시됩니다. 앱 로그와 콘솔 날짜가 하루 다르면 수집 실패로 판단하기 전에 프로젝트 timezone을 확인하세요.

#### 3. 사용자 화면 여정: Flows

<p align="center">
  <a href="Docs/Screenshots/mixpanel/05-flows-screen-journey.png"><img src="Docs/Screenshots/mixpanel/05-flows-screen-journey.png" alt="Mixpanel Flows expanded by Screen Name" width="900"></a>
</p>

웹 콘솔에서 화면 이동만 남기는 설정은 다음과 같습니다.

1. **Create New → Flows**를 엽니다.
2. 기준 step으로 **Screen Viewed**를 선택합니다.
3. 예시처럼 이후 이동을 보려면 **0 Steps before, 3 Steps after**로 설정합니다.
4. **Expand Events by Property → Screen Viewed → Screen Name**을 선택합니다.
5. **Hide Events**에서 `feature_lab_action_tap`처럼 화면이 아닌 제품 이벤트를 숨깁니다.
6. 기간을 맞추고 **Uniques**로 사용자 단위의 Sankey 흐름을 확인합니다.

위 캡처의 기준점은 `FeatureLab`입니다. 여기서 갈래가 나뉘어 `feature_lab_action_tap`, `LiveTimeline`, `IntegrationScenarios`, `ProductList`, `Cart`로 퍼집니다. 데모를 조작한 순서가 그대로 남은 셈입니다.

읽을 때 두 가지를 유념하세요.

- Flows는 로그 한 줄이 아니라 같은 `distinct_id`의 이벤트를 시간순으로 묶은 **집계 여정**입니다. 사용자가 한 명이면 그 한 명의 경로가 100%로 표시됩니다.
- `Drop-off`는 오류가 아닙니다. 지정한 step 수 안에서 다음 화면이 없었다는 뜻입니다.

특정 사용자만 보려면 **Filter → Distinct ID**로 좁히거나, **Users**에서 그 프로필의 이벤트 타임라인을 봅니다.

#### 4. 앱에서 `Screen Viewed` 만들기

기능 코드에서는 Mixpanel SDK를 직접 호출하지 않고 논리적 화면이 실제로 노출된 지점에서 TraceKit만 호출합니다. 아래 코드는 데모의 checkout 여정에서 사용하는 실제 형태입니다.

```swift
await TraceKit.trackScreen(
    "Checkout",
    contextID: contextID,
    screenClass: "IntegrationScenariosView",
    properties: ["journey": .string("checkout_demo")]
)
```

SwiftUI의 정적인 화면은 데모의 `trackScreen` modifier처럼 `contextID`가 준비된 뒤 한 번만 보고합니다.

```swift
IntegrationScenariosView()
    .trackScreen(
        "IntegrationScenarios",
        contextID: contextID,
        screenClass: "IntegrationScenariosView"
    )
```

`MixpanelTraceDestination`은 Core의 `TraceScreenView`를 Mixpanel 관례로 한 곳에서 변환합니다. `Screen Name`은 adapter가 canonical 값으로 덮어씁니다. `Screen Name`, `Screen Class`, `Previous Screen`은 예약 property로 보고 호출부의 추가 `properties`에는 직접 넣지 마세요.

```swift
func track(_ screen: TraceScreenView) async {
    var properties = screen.properties
    properties["Screen Name"] = .string(screen.name)

    if let screenClass = screen.screenClass {
        properties["Screen Class"] = .string(screenClass)
    }
    if let previousScreen = screen.previousScreen {
        properties["Previous Screen"] = .string(previousScreen)
    }

    await client.track(
        event: "Screen Viewed",
        properties: properties
    )
}
```

여정을 잇는 두 식별자는 역할이 다릅니다.

| 값 | 계산·사용 주체 | 역할 |
|---|---|---|
| `contextID` | TraceKit | scene/session별 현재 화면을 격리하고 `Previous Screen`을 계산 |
| Mixpanel `distinct_id` | Mixpanel SDK | 같은 사용자의 이벤트를 묶어 Flows와 Unique Users를 계산 |
| `Screen Name` | 앱 → adapter | Insights와 Flows에서 펼칠 논리적 화면 이름 |
| `Screen Class` | 앱 → adapter | 실제 SwiftUI/UIKit 화면 타입 또는 소유 화면 |

현재 Mixpanel adapter는 `contextID` 자체를 event property로 보내지 않습니다. 따라서 같은 `contextID`만 전달했다고 Mixpanel 사용자가 연결되는 것은 아닙니다. 로그인 성공 뒤 안정적인 내부 사용자 ID를 설정하고, 계정 전환에는 새 ID를 전달하며, 모든 logout 경로에서 반드시 `nil`을 전달합니다.

```swift
// 로그인 또는 복원 성공 뒤
await TraceKit.setUser(
    id: authenticatedUser.id,
    attributes: ["plan": .string(authenticatedUser.plan)]
)

// 모든 logout 경로
await TraceKit.setUser(id: nil)
```

식별 전에는 Mixpanel Swift SDK 6.3.0이 `$device:<UUID>` 형태의 익명 `distinct_id`를 사용합니다. `identify`는 이후 이벤트를 로그인 사용자에게 연결하고, 이 데모의 adapter는 계정 전환 시 `reset → identify`, logout 시 `reset`하여 이전 사용자의 여정과 People property가 다음 사용자에게 섞이지 않게 합니다.

화면 분석을 제품에 적용할 때는 다음을 함께 지킵니다.

- `trackAutomaticEvents`를 `false`로 유지하고 `TraceKit.trackScreen`을 화면 수집의 단일 입력으로 사용합니다.
- 화면 이름은 고정된 semantic 이름으로 관리하고 객체 설명이나 runtime 타입 문자열로 만들지 않습니다.
- 하나의 실제 화면에서 단계가 바뀌는 flow라면 `Screen Name`은 `Cart`·`Checkout`처럼 바꾸되 `Screen Class`는 실제 소유 화면 타입으로 유지합니다.
- `contextID`가 `nil`인 첫 프레임에는 보고하지 않고, 같은 노출을 `.task`, `.onAppear`, 수동 버튼에서 중복 전송하지 않습니다.
- 같은 `contextID`의 첫 화면에는 직전 화면이 없으므로 `Previous Screen`이 생략되는 것이 정상입니다.
- 앱 구현을 확인할 때는 **Events 수신 → Insights 집계 → Flows 여정 → identity** 순서로 좁혀 갑니다.

#### Feature Flags — 제어 평면 슬롯의 두 번째 구현

여기까지는 전부 데이터 평면이었습니다. signal이 앱에서 벤더로 나가는 길입니다. Feature Flags는 반대 방향입니다. 콘솔에서 값을 바꾸면 앱 동작이 바뀝니다.

Firebase Remote Config가 하던 일과 같고, 실제로 **같은 슬롯**에 들어갑니다.

| | Firebase Remote Config | Mixpanel Feature Flags |
|---|---|---|
| TraceKit 슬롯 | `TraceConfigProvider` | 같음 |
| 데모의 구현체 | `FirebaseRemoteConfigProvider` | `MixpanelFlagsConfigProvider` |
| 값이 바뀔 때 | realtime listener가 알려 준다 | 알림이 없다. `refresh()`로 직접 받아온다 |

##### 왜 데모에 넣었나

데이터 평면만 추상화하면 벤더를 갈아 끼울 때 “런타임 동적 설정”이 통째로 사라집니다. `TraceConfigProvider`는 그 구멍을 메우려고 만든 슬롯인데, 구현이 Firebase 하나뿐이면 정말 벤더 중립인지 확인할 방법이 없습니다. 두 번째 구현이 그 확인입니다.

##### 슬롯은 하나뿐이다

`withConfigProvider`는 provider를 하나만 받습니다. Firebase와 Mixpanel을 동시에 쓸 수 없습니다.

```swift
static func usesMixpanelControlPlane(firebaseReady: Bool, arguments: [String]) -> Bool {
    arguments.contains("-TraceKitControlPlaneMixpanel") || !firebaseReady
}
```

Firebase가 구성돼 있으면 Firebase가 슬롯을 차지합니다. 실행 인자를 주면 Mixpanel로 넘깁니다. `GoogleService-Info.plist`를 빼도 Mixpanel이 그 자리를 이어받습니다.

##### 초기화

`featureFlagsEnabled`는 기본값이 `false`입니다. 짧은 `initialize` 오버로드에는 이 인자가 없으므로 `MixpanelOptions`로 초기화해야 flags API가 원격 값을 받아옵니다.

```swift
Mixpanel.initialize(options: MixpanelOptions(
    token: token,
    trackAutomaticEvents: false,
    featureFlagsEnabled: true
))
```

##### 콘솔에 만들 flag

**Flag Key가 코드에서 읽는 이름입니다.** Mixpanel은 Flag Name에서 Key를 자동으로 만드는데, `TraceKit min level`이라고 적으면 `trace_kit_min_level`이 됩니다. 생성 화면에서 Key를 직접 고쳐야 합니다.

| Flag Key | Flag Type | 값 예시 | 적용되는 곳 |
|---|---|---|---|
| `tracekit_min_level` | Dynamic Config | `"warning"` | `minimumLevel` |
| `tracekit_sampling_rate` | Dynamic Config | `"0.5"` | `defaultPolicy.sampleRate` |
| `tracekit_rate_limit_per_minute` | Dynamic Config | `"60"` (0이면 미적용) | `defaultPolicy.rateLimit` |
| `tracekit_enable_crashlytics` | Feature Gate | `true` | `firebase.crashlytics` |
| `tracekit_enable_analytics` | Feature Gate | `true` | `firebase.analytics` · `mixpanel.analytics` |
| `tracekit_enable_performance` | Feature Gate | `true` | `firebase.performance` |

`tracekit_enable_sanitizer`는 만들지 않습니다. Firebase 쪽과 같은 이유입니다. 제어 평면을 갈아 끼워도 개인정보 경계는 원격에서 완화할 수 없어야 합니다.

<p align="center">
  <a href="Docs/Screenshots/mixpanel/06-feature-flags.png"><img src="Docs/Screenshots/mixpanel/06-feature-flags.png" alt="Mixpanel Feature Flags list" width="900"></a>
</p>

##### payload 에디터의 함정 (실측)

payload 입력칸은 JSON 하이라이팅을 해서 JSON 에디터처럼 보이지만, 동작은 다릅니다. 콘솔의 저장 요청을 가로채 실측한 결과입니다.

- **서버가 문자열만 받습니다.** `0.5`처럼 숫자로 입력하면 콘솔이 `"value": 0.5`로 PUT을 보내고 서버가 `400 — Invalid value for field 'value'`로 거부합니다. **UI는 이 실패를 표시하지 않고 "Saved" 배지를 그대로 보여줍니다.** 값이 사라졌다면 이것부터 의심하세요.
- `"warning"`, `"0.5"`처럼 따옴표로 감싸 입력하면 저장됩니다. 단 SDK에는 따옴표까지 포함된 문자열(`"variant_value": "\"0.5\""`)로 내려옵니다.

`MixpanelFlagsConfigProvider`가 이 동작을 흡수합니다. 감싼 따옴표를 벗긴 뒤 숫자·불리언은 문자열 파싱까지 시도합니다. 콘솔 입력 규칙은 하나만 기억하면 됩니다. **값은 항상 따옴표로 감싼다.**

##### flag가 없을 때

콘솔에 flag가 없으면 provider는 그 항목을 **건드리지 않습니다**. 빌더에서 정한 기준값이 그대로 남습니다. 원격에 값이 없다는 것을 “비활성”으로 해석하면 콘솔 설정 하나를 빠뜨렸을 때 벤더가 통째로 꺼집니다.

##### 검증

1. 콘솔에서 flag를 만들고 값을 넣은 뒤 활성화합니다. **Draft 상태에서는 SDK가 값을 받지 못합니다.**
2. `-TraceKitControlPlaneMixpanel` 인자로 앱을 실행합니다.
3. Feature Lab에서 `Info`와 `Warning` 로그를 보내고 Timeline을 봅니다.

<p align="center">
  <a href="Docs/Screenshots/mixpanel/07-flags-applied-timeline.png"><img src="Docs/Screenshots/mixpanel/07-flags-applied-timeline.png" alt="Timeline with min level applied from Mixpanel flag" width="360"></a>
</p>

위 캡처가 실제 검증 결과입니다. `tracekit_min_level = warning`이 적용되어 **INFO 로그는 Timeline에 없고 WARNING만 남았습니다.** 맨 위의 `초기화 전 버퍼링`은 flag가 적용되기 전에 pending buffer로 들어간 로그라 남는 것이 정상입니다.

콘솔에서 값을 바꾼 뒤에는 앱을 다시 실행하거나 `refresh()`를 호출합니다. Firebase와 달리 알림이 오지 않습니다.

## 5. 신호별 전송 결과 비교

여기까지는 벤더별로 나눠서 봤습니다. 이제 **같은 signal 하나**가 벤더마다 어디까지 도달하는지 비교합니다.

로그 채널이 좋은 예입니다. 로그는 어느 벤더에서도 독립된 issue가 되지 않습니다. Crashlytics와 Sentry는 로그를 **뒤따르는 에러에 붙는 breadcrumb**로만 보관하고, Mixpanel은 아예 받지 않습니다. 그래서 로그만 보내 놓고 콘솔에서 찾으면 아무것도 없습니다.

확인 방법은 로그와 에러를 이어서 보내는 것입니다. 2026년 8월 26일 iPhone 17 Pro Simulator에서 Feature Lab의 `Info`를 누른 뒤 `Typed Error`를 눌렀습니다.

```swift
await TraceKit.log(
    level: .info,
    "Feature Lab INFO 로그",
    category: "FeatureLab",
    contextID: contextID,
    metadata: ["action_id": .string("logInfo")]
)

await TraceKit.record(
    FeatureLabDemoError.paymentDeclined,
    severity: .error,
    category: "FeatureLab",
    contextID: contextID,
    metadata: ["flow": .string("checkout")]
)
```

### 5.1 Timeline — 로컬 수신

<p align="center">
  <a href="Docs/Screenshots/log-flow/01-timeline-log-and-error.png"><img src="Docs/Screenshots/log-flow/01-timeline-log-and-error.png" alt="Timeline log and typed error" width="300"></a>
  <a href="Docs/Screenshots/log-flow/02-timeline-log-detail.png"><img src="Docs/Screenshots/log-flow/02-timeline-log-detail.png" alt="Timeline log detail" width="300"></a>
</p>

Timeline에는 `Feature Lab INFO 로그`가 독립된 log signal로 즉시 기록되고, 같은 `contextID`의 `FeatureLabDemoError.paymentDeclined`가 뒤따릅니다. 상세 화면에서 로컬 수신 시각, level, category, source, metadata와 correlation ID를 확인할 수 있습니다.

### 5.2 Sentry와 Crashlytics — breadcrumb로만 남는다

[![Sentry typed error with TraceKit breadcrumb](Docs/Screenshots/analytics-demo/03-sentry-adapter-breadcrumb.png)](Docs/Screenshots/analytics-demo/03-sentry-adapter-breadcrumb.png)

두 adapter 모두 로그를 독립 issue로 만들지 않습니다. breadcrumb로만 보관합니다.

- **Sentry**: `capture(error:)`가 만든 issue의 `Breadcrumbs`에 `Feature Lab INFO 로그`와 `action_id=logInfo`가 붙었습니다. 위 캡처의 시각은 UTC입니다. Timeline의 실행 순서와 일치합니다.
- **Crashlytics**: `record(error:)`가 만든 non-fatal event의 `로그 및 탐색경로` 탭에서 같은 로그를 확인합니다. 캡처는 [4절 Crashlytics](#crashlytics--breadcrumb과-커스텀-키)에 있습니다.

```swift
// FirebaseCrashlyticsTraceDestination
crashlytics.log("[INFO] [FeatureLab] Feature Lab INFO 로그")
crashlytics.record(error: error.error, userInfo: userInfo)

// SentryTraceDestination
SentrySDK.addBreadcrumb(crumb)
SentrySDK.capture(error: error.error)
```

### 5.3 Mixpanel — 아예 받지 않는다

<p align="center">
  <a href="Docs/Screenshots/log-flow/05-mixpanel-log-not-routed.png"><img src="Docs/Screenshots/log-flow/05-mixpanel-log-not-routed.png" alt="Mixpanel log event not routed" width="700"></a>
</p>

Mixpanel Events에서 같은 로그 이름을 검색하면 `0 matches`가 나옵니다. 이는 실패가 아니라 `MixpanelTraceDestination`이 `TraceAnalyticsDestination`과 `TraceUserContextDestination`만 채택하고 log/error 채널은 받지 않는 의도된 결과입니다. Mixpanel에서는 `feature_lab_action_tap`, `Screen Viewed` 같은 제품 분석 event만 확인합니다.

| 확인 위치 | 로그가 보이는 방식 | 로그만 전송했을 때 |
|---|---|---|
| Timeline | 독립 log signal과 전체 metadata | 즉시 표시 |
| Firebase Crashlytics | non-fatal/crash event의 log breadcrumb | 독립 issue 없음 |
| Sentry | error/issue의 breadcrumb | 독립 issue 없음 |
| Mixpanel | 지원하지 않음 | event가 생기지 않는 것이 정상 |

## 6. Adapter 매핑

| TraceKit channel | Local | Firebase | Sentry | Mixpanel |
|---|---|---|---|---|
| Log | OSLog, File, Timeline | Crashlytics breadcrumb | Breadcrumb | - |
| Error | Timeline | Crashlytics | Issue | - |
| Event / Screen | Timeline | Analytics | - | Event / `Screen Viewed` |
| Span | Timeline | Performance | Transaction/Span | - |
| User context | Timeline | Crashlytics | User | Identify/People |
| Diagnostic | Timeline | SDK 자동 수집과 중복 방지 | SDK 자동 수집과 중복 방지 | - |

같은 TraceKit 이벤트가 Firebase와 Mixpanel에 각각 한 번씩 보이는 것은 의도한 fan-out입니다. 한 벤더 안에서 두 번 보이면 자동 수집이나 중복 adapter 등록을 먼저 확인하세요.

위 표는 channel별 destination, 즉 데이터 평면입니다. 제어 평면은 채널이 아니라 슬롯 하나이므로 표에 넣지 않았습니다. `TraceConfigProvider` 구현은 [Firebase Remote Config](#remote-config--게시한-매개변수)와 [Mixpanel Feature Flags](#feature-flags--제어-평면-슬롯의-두-번째-구현) 둘 중 하나만 동시에 씁니다.

### 제품 앱으로 옮길 때의 팁

- 기능 코드에는 `import Firebase`, `import Sentry`, `import Mixpanel`을 넣지 않고 `TraceKit` semantic API만 호출합니다.
- 한 이벤트에는 한 의미와 한 성공 조건만 둡니다. `checkout_completed`는 결제 요청 시점이 아니라 실제 성공이 확정된 지점에서 한 번만 보냅니다.
- event와 property 이름은 고정 `snake_case`로 관리하고 runtime 문자열로 조합하지 않습니다. 숫자를 문자열로 감싸지 않고 적용되지 않는 property는 빈 문자열 대신 생략합니다.
- 로그 문자열을 파싱해 span이나 event로 복원하지 않습니다. 성능은 `startSpan`/`endSpan`, 분석은 `track`, 장애는 `record` 채널을 사용합니다.
- 같은 adapter가 여러 채널을 구현하면 같은 인스턴스를 등록해야 ordered lane과 user context 순서가 유지됩니다.
- Remote Config fetch가 실패하면 마지막 정상 설정을 유지합니다. 잘못된 sampling 값은 조용히 보정하지 말고 Core validation에서 거부되게 둡니다.
- 외부 콘솔은 eventual consistency가 있으므로 반복 탭으로 데이터를 늘리지 말고 고유 `contextID`와 timestamp로 한 번의 실행을 추적합니다.

## 7. 개인정보와 배포 경계

이 데모가 지키는 규칙입니다. 제품 앱으로 옮길 때 그대로 가져가세요.

- sanitizer는 destination보다 먼저 실행됩니다. 벤더 SDK가 원본 문자열을 볼 기회 자체가 없습니다.
- Mixpanel의 IP 기반 City·Region·Country 추론은 초기화 직후 비활성화합니다. SDK 6.3.0은 생성자 옵션이 없어 이전 실행의 pending queue가 생성 중 먼저 flush되는 경우까지 `ip=0`을 보장하지 않습니다. 엄격한 no-IP 정책에는 proxy 또는 생성자 옵션을 지원하는 SDK가 필요합니다.
- Mixpanel People property는 명시한 `plan`만 허용하며 email, 이름, 전화번호를 보내지 않습니다.
- 마스킹된 식별자는 `identify`에 사용하지 않습니다.
- 사용자 전환에서는 이전 People property를 제거하고 새 사용자를 식별합니다.
- 허용된 원본 `Error`의 `NSError.userInfo`와 `localizedDescription`은 metadata sanitizer의 보호 범위가 아닙니다. error payload 자체에 PII를 넣지 않습니다.
- EU/California 등 consent가 필요한 사용자가 범위에 들어오면 SDK 초기화 전 opt-in gate를 추가해야 합니다.
- Release token은 기본적으로 비어 있어 명시적으로 설정하기 전에는 Mixpanel이 비활성화됩니다.
- 배포 전 Xcode aggregate privacy report와 App Store Connect Privacy Nutrition Label에서 User ID, Device ID, Product Interaction 수집을 검토합니다.

## 8. 검증

Core와 데모를 각각 테스트합니다.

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

## 9. 문제 해결

| 증상 | 확인할 것 |
|---|---|
| Mixpanel이 “미등록 · 설정 없음” | 파일명이 `MixpanelConfig.plist`인지, target resource에 포함됐는지, DebugToken이 비어 있지 않은지 확인 |
| Firebase가 비활성 | `GoogleService-Info.plist`의 bundle ID가 `com.tracekit.TraceKitDemo`와 일치하는지 확인 |
| Sentry가 비활성 | `Sentry.plist`의 DSN과 Debug/Release enabled 값을 확인 |
| Timeline에는 있고 외부 콘솔에는 없음 | adapter 등록 상태, Remote Config의 destination disable 목록, 외부 콘솔 시간 범위를 확인 |
| 로그를 보냈지만 issue가 없음 | 정상일 수 있음. Crashlytics/Sentry log는 breadcrumb이므로 같은 `contextID`의 typed error 또는 실제 crash를 뒤이어 전송 |
| 이벤트가 두 번 보임 | Firebase 자동 화면 수집과 Mixpanel automatic events가 꺼져 있는지 확인 |
| 다른 사용자의 event가 이어짐 | 모든 logout에서 `TraceKit.setUser(id: nil)`을 호출하는지 확인 |
| `Previous Screen`이 비어 있음 | 화면과 뒤따르는 event가 같은 `contextID`를 사용했는지, context 준비 전에 화면을 전송하지 않았는지 확인 |
| A/B Test 문구가 바뀌지 않음 | parameter 게시 여부, `지금 Fetch` 결과, 값의 출처, 허용값(`baseline`·`variant_a`)을 순서대로 확인 |
| Crashlytics stack이 심볼화되지 않음 | crash 바이너리와 dSYM UUID 일치, app·Debug dylib symbol 포함, Firebase 업로드 후 같은 바이너리로 재현했는지 확인 |
| Sentry에 missing debug file 경고 | Crashlytics 업로드와 별개로 Sentry symbol upload를 구성하고 경고에 표시된 UUID를 업로드 |
| 변경한 테스트가 이전 결과로 실패 | 캐시된 Derived Data를 재사용하지 말고 고유한 `-derivedDataPath`로 다시 실행 |

더 자세한 adapter 작성 원칙은 [ADAPTER_GUIDE.md](Sources/Infrastructure/ADAPTER_GUIDE.md), Core 설계는 [TraceKit Architecture Review](../../Documents/TraceKit_Architecture_Review.md)를 참고하세요.
