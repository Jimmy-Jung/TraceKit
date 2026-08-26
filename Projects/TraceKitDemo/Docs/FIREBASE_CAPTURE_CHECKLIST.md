# Firebase Console 캡처 체크리스트

작성: JunyoungJung · 2026-08-26

TraceKitDemo가 실제로 데이터를 만들어내는 Firebase Console 화면을 빠짐없이, 재현 가능한 순서로 캡처하기 위한 실행 목록입니다. 콘솔 메뉴 이름은 `TraceKit` 프로젝트(Spark 요금제, iOS 앱 `com.tracekit.TraceKitDemo`)에서 직접 확인한 2026-08-26 기준 한국어 UI 라벨입니다.

- 앱이 보내는 신호의 원천은 `Sources/Presentation/**`, 변환 규칙은 `Sources/Infrastructure/Firebase*TraceDestination.swift`입니다.
- 링크된 Firebase 제품은 Analytics · Crashlytics · Performance · Remote Config 네 개뿐입니다(`Project.swift`). 이 문서는 그 네 제품이 만들어내는 콘솔 화면만 다룹니다.

## 0. 사전 준비

| 항목 | 내용 | 확인 방법 |
|---|---|---|
| 설정 파일 | `Resources/GoogleService-Info.plist` 존재, bundle ID `com.tracekit.TraceKitDemo` | 앱 System Hub → Adapters & Diagnostics에서 Firebase "등록됨" |
| DebugView | scheme에 `-FIRDebugEnabled`, `-FIRAnalyticsDebugEnabled` 이미 포함(`Project.swift`) | 콘솔 DebugView에 기기가 나타남 |
| 화면 자동 수집 | `FirebaseAutomaticScreenReportingEnabled = false` | `screen_view`가 이중 집계되지 않음 |
| dSYM | 크래시 캡처 전에 **먼저** 업로드 | `xcrun dwarfdump --uuid`로 app/dSYM UUID 일치 |
| 요금제 | Spark(무료). BigQuery 연결은 Blaze 필요 | 콘솔 좌하단 요금제 배지 |
| 시간대 | 콘솔 리포트 기준 시간대와 KST 차이 | 날짜가 하루 어긋나면 수집 실패로 오판하지 말 것 |

> **레거시 데이터 주의**: 콘솔 커스텀 trace 목록에 현재 코드에 없는 `firebase_demo_operation`이 남아 있습니다. 저장소 전체 grep 결과 해당 이름은 소스에 존재하지 않습니다. 과거 빌드의 잔재이므로 캡처 프레임에서 제외하거나 캡션에 명시하세요.

### 캡처 전 마스킹 대상

프로젝트 ID(`tracekit-a6648`), GOOGLE_APP_ID, Firebase Installation ID, 기기 식별자, IP 기반 위치(Realtime 상단 지도), 계정 이메일. 사용자 ID `demo-user`와 `plan=demo`는 합성값이므로 노출해도 됩니다.

실제 캡처에서 확인된 추가 마스킹 대상:

| 대상 | 나타나는 곳 | 이유 |
|---|---|---|
| `trace_location`의 절대 경로 | Crashlytics 이슈 상세 → 키 | `/Users/<이름>/...` 형태로 개발 머신 사용자명과 디렉터리 구조가 그대로 들어감. TraceKit이 `#file`을 쓰기 때문 |
| Remote Config 게시자 이름 | Remote Config 매개변수 목록의 `최종 게시` 열 | 실명 노출 |
| Sentry DSN의 조직 ID | Performance → 네트워크 요청의 `o…….ingest.us.sentry.io` | 조직 식별자 |
| Realtime 상단 지도 | Realtime 개요 | IP 기반 위치. 지도 아래까지 스크롤해 프레임에서 빼는 편이 마스킹보다 깔끔함 |

### 저장 규칙

`Docs/Screenshots/firebase/NN-<슬러그>.png`. 기존 `Docs/Screenshots/consoles/firebase-analytics.png`는 그대로 두고, 새 캡처는 이 폴더에 번호 순으로 쌓습니다. 콘솔 캡처는 README에서 최대 900px로 표시합니다.

---

## Phase 1 — 즉시 반영 (앱 조작 직후 수 초 ~ 수 분)

이 구간을 먼저 끝내야 파이프라인이 살아 있다는 증거를 확보한 상태에서 이후 지연 리포트를 기다릴 수 있습니다.

### 1-1. Analytics → DebugView

| 항목 | 값 |
|---|---|
| 경로 | 애널리틱스 → DebugView |
| 앱 조작 | Feature Lab → `Analytics Event` 탭 → `Screen View` 탭 |
| 확인 | 스트림에 `feature_lab_action_tap`, `screen_view`가 순서대로 표시. 상단 `디버그 기기` 카운터가 0으로 보여도 스트림에 데이터가 흐르면 정상 |
| 프레임 | 이벤트를 펼쳐 파라미터 `element_id=analytics_event`, `element_type=button` 이 보이게 |
| 지연 | 수 초 |
| 파일 | `01-debugview-event-parameters.png` |

`screen_view`는 `AnalyticsParameterScreenName=FeatureLab`, `AnalyticsParameterScreenClass=FeatureLabView`, `previous_screen`을 함께 보냅니다. 별도 프레임으로 한 장 더 남기면 화면 추적 규약 설명에 그대로 쓸 수 있습니다 → `02-debugview-screen-view.png`.

### 1-2. Analytics → DebugView (화면 여정)

| 항목 | 값 |
|---|---|
| 앱 조작 | Scenarios → `결제 성공` 실행 |
| 확인 | `ProductList` → `Cart` → `Checkout` → `OrderComplete` → `IntegrationScenarios` 순서의 `screen_view` + `checkout_completed` |
| 프레임 | 여정 전체가 한 화면에 들어오도록 세로로 맞춤 |
| 파일 | `03-debugview-checkout-journey.png` |

`결제 실패`는 `PaymentError` + `checkout_failed(reason=card_limit_exceeded)`, `작업 취소`는 `CheckoutCancelled` + `checkout_cancelled(reason=user_cancelled)`를 만듭니다. 세 시나리오를 한 장에 담지 말고 필요한 것만 개별 캡처하세요.

### 1-3. Analytics → Realtime Analytics

| 항목 | 값 |
|---|---|
| 경로 | 애널리틱스 → Realtime Analytics (좌측 "프로젝트 바로가기"에도 있음). 화면 목록은 `페이지 제목 및 화면 이름별 조회수` 카드 |
| 앱 조작 | UIKit Demo에서 입력 제출 → 상세 이동 → alert 확인/취소 → Timeline 열기 |
| 확인 | 이벤트 카드에 `uikit_input_submitted`, `uikit_detail_tap`, `uikit_alert_presented`, `uikit_alert_action`, `uikit_timeline_tap` |
| 프레임 | 지난 30분 활성 사용자 + 이벤트 수 카드 |
| 지연 | 수 분 |
| 파일 | `04-realtime-uikit-events.png` |

### 1-4. Crashlytics → Issues (non-fatal)

| 항목 | 값 |
|---|---|
| 경로 | Crashlytics (좌측 바로가기) → 필터링 → 이벤트 유형 = **심각하지 않음** (URL 파라미터는 `types=error`) |
| 앱 조작 | Feature Lab → `Typed Error` / UIKit Demo → 에러 버튼 |
| 확인 | `FeatureLabDemoError`, `UIKitDemoError`가 **타입별로 분리된** 이슈로 생성 |
| 프레임 | 이슈 목록에서 두 타입이 각각 한 줄씩 보이게 |
| 지연 | 수 분 |
| 파일 | `05-crashlytics-nonfatal-issues.png` |

어댑터가 `NSError`로 재합성하지 않고 원본 동적 타입을 그대로 넘기기 때문에 그루핑이 갈립니다. 이 캡처가 그 설계 근거의 증거입니다.

### 1-5. Crashlytics → 이슈 상세 → Logs / Keys / 사용자 ID

| 항목 | 값 |
|---|---|
| 앱 조작 순서 | ① Feature Lab → `Login Context` ② 로그 버튼 몇 개 ③ `Typed Error` |
| 탭 이름 | 이슈 상세의 탭은 `스택 추적` · `키` · `로그 및 탐색경로` · `데이터` · `출시` |
| 확인 (로그 및 탐색경로) | 에러 직전 breadcrumb에 `[INFO] [카테고리] 메시지` 형태의 TraceKit 로그. Analytics 이벤트(`screen_view`)도 같은 목록에 섞여 표시됨 |
| 확인 (키) | `flow`, `screen`, `trace_category`, `trace_context_id`, `trace_severity`, `nserror-domain`. 사용자 컨텍스트를 먼저 설정했다면 `plan = demo` |
| 확인 (사용자) | 사용자 ID `demo-user` |
| 프레임 | `로그 및 탐색경로` 1장, `키` 1장 |
| 파일 | `06-crashlytics-breadcrumb-logs.png`, `07-crashlytics-keys-user.png` |

순서가 중요합니다. `Login Context`를 **에러보다 먼저** 눌러야 사용자 컨텍스트가 이슈에 붙습니다. 어댑터는 컨텍스트 변경 시점에만 SDK를 호출하고 로그 1건마다 호출하지 않습니다.

### 1-6. Remote Config → 매개변수

| 항목 | 값 |
|---|---|
| 경로 | Remote Config (좌측 바로가기) |
| 준비 | 키 게시: `tracekit_min_level`, `tracekit_sampling_rate`, `tracekit_enable_crashlytics`, `tracekit_enable_analytics`, `tracekit_enable_performance`, `tracekit_enable_sanitizer`, `tracekit_demo_variant` |
| 프레임 | 7개 키와 값이 모두 보이는 목록 |

> 콘솔에는 7개만 등록돼 있습니다. `FirebaseRemoteConfigProvider`가 읽는 `tracekit_rate_limit_per_minute`는 **미등록** 상태라 항상 기준값으로 떨어집니다. 이 키까지 캡처하려면 먼저 콘솔에 추가하세요.
| 파일 | `08-remoteconfig-parameters.png` |

### 1-7. Remote Config 적용 결과 (콘솔 + 앱 한 쌍)

| 항목 | 값 |
|---|---|
| 조작 | 콘솔에서 `tracekit_min_level`을 `warning`으로 변경 후 **게시** → 앱 System Hub → Remote Config → `지금 Fetch` |
| 확인 (앱) | fetch 상태 `success`, 값의 출처 `remote`, 적용된 최소 레벨 |
| 확인 (콘솔) | 게시 이력에 방금 버전 |
| 파일 | `09-remoteconfig-publish-history.png` + 앱 화면 `Docs/Screenshots/app/07-remote-config.png` 재촬영 |

`tracekit_enable_sanitizer`는 콘솔에 값이 있어도 **무시**됩니다. 개인정보 경계는 빌더에서 고정되며 원격으로 완화할 수 없습니다. 이 키를 `false`로 게시한 뒤 Feature Lab → `Privacy Payload`를 눌러 Timeline에 여전히 마스킹된 값이 남는 것을 함께 캡처하면 정책의 강력한 증거가 됩니다 → `10-remoteconfig-sanitizer-ignored.png`.

### 1-8. Remote Config → 변경사항 비교

| 항목 | 값 |
|---|---|
| 경로 | Remote Config → 게시 이력 → 두 버전 비교 |
| 프레임 | 변경된 키의 이전/이후 값 diff |
| 파일 | `11-remoteconfig-version-diff.png` |

---

## Phase 2 — 크래시 (별도 빌드 관리 필요)

**dSYM을 먼저 업로드한 뒤** 같은 바이너리로 크래시를 재현하세요. 크래시 후 다시 빌드하면 UUID가 달라져 심볼화가 불가능합니다.

이 프로젝트의 기본 Debug 설정은 `DEBUG_INFORMATION_FORMAT=dwarf`라서 dSYM이 생성되지 않습니다. 검증 빌드에만 설정을 덮어쓰세요.

```bash
xcodebuild -workspace TraceKitDemo.xcworkspace -scheme TraceKitDemo \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath <경로> DEBUG_INFORMATION_FORMAT=dwarf-with-dsym build

./Tuist/.build/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols \
  -gsp Resources/GoogleService-Info.plist -p ios \
  <경로>/Build/Products/Debug-iphonesimulator/TraceKitDemo.app.dSYM
```

Swift Debug 빌드는 앱 코드가 `TraceKitDemo.debug.dylib`에 들어가므로 **dSYM 안에 UUID가 두 개**(app 실행 파일 + debug dylib) 있습니다. `upload-symbols`는 둘 다 올립니다. 실제 크래시를 심볼화하는 쪽은 **debug dylib의 UUID**입니다.

Debug 빌드로 크래시를 내면 이슈 제목이 함수 이름 대신 `__debug_main_executable_dylib_entry_point`(SIGTRAP)로 잡힙니다. 진입점 심볼이 dylib 쪽이기 때문이며, 실제 `fatalError` 위치는 이슈 상세의 `스택 추적` **프레임 1**에서 확인합니다.

```text
0   libswiftCore.dylib   $ss17_assertionFailure__4file4line5flags…
1   TraceKitDemo.debug   CrashDemoViewModel.swift:178
                         CrashDemoViewModel.triggerRealCrash(contextID:) + 178
…
17  TraceKitDemo.debug   TraceKitDemoApp.swift:12  main + 12
```

**이슈 목록은 즉시 나타나지만 이슈 상세(스택·키·로그)는 몇 분 더 걸립니다.** 상세가 "데이터가 없습니다"로 보이면 수집 실패가 아니라 인덱싱 지연입니다.

**과거 크래시는 되살릴 수 없습니다.** dSYM 없이 `dwarf`로 빌드한 바이너리의 UUID는 콘솔에 `누락(필수)`로 영구히 남습니다. 이 프로젝트에는 그런 UUID가 5개(이벤트 11건) 남아 있습니다.

### 2-1. Crashlytics → Issues (치명적)

| 항목 | 값 |
|---|---|
| 앱 조작 | UIKit Demo → crash 스위치 ON → destructive alert 확인, 또는 Crash Lab의 `fatalError` / NSException / force unwrap / array index |
| 필수 후속 | **앱을 다시 실행**해야 리포트가 업로드됨 |
| 확인 | 스택 프레임에 `TraceKitDemo` 함수명이 심볼화되어 표시 |
| 프레임 | 이슈 상세의 스택 트레이스 상단 |
| 지연 | 재실행 후 수 분 |
| 파일 | `12-crashlytics-fatal-symbolicated.png` |

크래시 종류를 두 개 이상(`fatalError`, NSException) 재현하면 이슈가 분리되는 것을 한 장에 담을 수 있습니다.

### 2-2. Crashlytics → 크래시 없는 사용자 대시보드

| 항목 | 값 |
|---|---|
| 프레임 | 상단 crash-free 지표 + 최근 24시간 그래프 |
| 파일 | `13-crashlytics-crashfree-dashboard.png` |

### 2-3. DevOps → Release Monitoring (선택)

크래시가 특정 버전에 몰린 상태를 만들 수 있으면 캡처합니다. 데모에서 버전을 올리지 않는다면 건너뜁니다.

---

## Phase 3 — Performance (반영 지연 있음)

Firebase Performance는 첫 데이터 처리에 시간이 걸립니다. Phase 1 조작을 마친 뒤 몇 시간 후 확인하세요.

### 3-1. Performance → 커스텀 trace

| 항목 | 값 |
|---|---|
| 경로 | DevOps 및 사용자 참여 → Performance → **커스텀 trace** 탭 |
| 앱 조작 | Feature Lab → `Measure Success` / `Measure Failure` / `Measure Cancelled` / `Manual Span`, Scenarios 3종 |
| 확인 | `feature_lab_measure_success`, `feature_lab_measure_failure`, `feature_lab_measure_cancelled`, `feature_lab_manual_span`, `demo_checkout_success`, `demo_checkout_paymentFailure`, `demo_checkout_cancellation` |
| 프레임 | 목록에서 TraceKit이 만든 trace가 자동 trace(`_app_start` 등)와 함께 보이게 |
| 파일 | `14-performance-custom-traces.png` |

**duration이 0ms가 아닌 것**이 이 캡처의 핵심입니다. 어댑터가 `spanStarted`에서 native `Trace`를 열고 `spanEnded`에서 닫기 때문에 실제 작업 시간이 기록됩니다.

### 3-2. Performance → 커스텀 trace 상세 (속성 · 메트릭)

| 항목 | 값 |
|---|---|
| 조작 | `demo_checkout_success` 클릭 |
| 확인 | 커스텀 메트릭 `duration_ms`, `success` / 커스텀 속성 `category=Checkout`, `status=success`, `scenario=success` |
| 프레임 | 속성 필터 드롭다운을 펼친 상태 |
| 파일 | `15-performance-trace-attributes.png` |

Firebase 제한(trace당 커스텀 속성 5개)에 맞춰 어댑터가 절단합니다. 속성이 5개까지만 보이는 것은 정상입니다.

### 3-3. Performance → 화면 렌더링

| 항목 | 값 |
|---|---|
| 경로 | Performance → **화면 렌더링** 탭 |
| 앱 조작 | 없음. SDK 자동 수집 |
| 파일 | `16-performance-screen-rendering.png` |

### 3-4. Performance → 네트워크 요청

| 항목 | 값 |
|---|---|
| 경로 | Performance → **네트워크 요청** 탭 |
| 확인 | `app-analytics-services.com`, `firebaseremoteconfig.googleapis.com`, `crashlyticsreports-pa.googleapis.com`, `api.mixpanel.com`, `*.ingest.us.sentry.io` |
| 파일 | `17-performance-network-requests.png` |

세 벤더로 실제 전송이 나가는 것을 한 화면에서 보여주는 캡처입니다. Sentry DSN이 URL에 노출되므로 **조직 ID 부분을 마스킹**하세요.

### 3-5. Performance → 앱 시작 시간

| 항목 | 값 |
|---|---|
| 프레임 | 상단 앱 시작 시간 추세 그래프 + 측정항목 보드 |
| 파일 | `18-performance-app-start.png` |

측정항목 보드의 빈 슬롯에 `duration_ms` 같은 커스텀 메트릭을 고정해두면 TraceKit span이 대시보드까지 올라온 모습을 담을 수 있습니다.

---

## Phase 4 — 24시간 이상 지연 리포트

Phase 1~3 조작을 하루 이상 누적한 뒤 캡처합니다. 하루 안에 끝내려면 이 구간은 다음 날로 미루세요.

### 4-1. 애널리틱스 → Events

| 항목 | 값 |
|---|---|
| 확인 | `feature_lab_action_tap`, `checkout_completed`, `checkout_failed`, `checkout_cancelled`, `uikit_*` 7종, `screen_view` |
| 프레임 | 이벤트 이름 + 카운트 + 사용자 수 컬럼 |
| 파일 | `19-analytics-events-list.png` |

### 4-2. 애널리틱스 → Events → 이벤트 상세

| 항목 | 값 |
|---|---|
| 조작 | `feature_lab_action_tap` 클릭 |
| 확인 | 파라미터 `element_id`, `element_type` 값 분포 |
| 파일 | `20-analytics-event-parameters.png` |

### 4-3. 애널리틱스 → Events Config (주요 이벤트 표시)

| 항목 | 값 |
|---|---|
| 조작 | `checkout_completed`를 주요 이벤트로 표시 |
| 파일 | `21-analytics-key-event-toggle.png` |

### 4-4. 애널리틱스 → Dashboard (화면 리포트)

| 항목 | 값 |
|---|---|
| 확인 | `FeatureLab`, `LiveTimeline`, `SystemHub`, `IntegrationScenarios`, `UIKitDemo`, `UIKitDemoDetail`, `ProductList`, `Cart`, `Checkout`, `OrderComplete` |
| 프레임 | 화면별 조회수 카드 |
| 파일 | `22-analytics-screens.png` |

자동 화면 수집을 껐기 때문에 이 목록은 전부 `TraceKit.trackScreen` 호출에서 나온 것입니다. 중복 항목이 보이면 자동 수집이 다시 켜졌는지 확인하세요.

### 4-5. A/B Testing → 실험

| 항목 | 값 |
|---|---|
| 경로 | A/B Testing (좌측 바로가기) |
| 준비 | `tracekit_demo_variant`를 사용하는 실험 생성, variant `baseline` / `variant_a`, 목표 지표는 `feature_lab_action_tap` |
| 프레임 | 실험 개요(변형·배포 비율·목표) 1장, 결과 1장 |
| 파일 | `23-abtest-experiment-setup.png`, `24-abtest-results.png` |

기존 `Docs/Screenshots/analytics-demo/06-firebase-ab-experiment.png`, `07-firebase-ab-app-result.png`와 중복되는지 먼저 확인하고, 중복이면 새로 찍지 말고 기존 파일을 재사용하세요.

---

## Phase 5 — 코드 추가가 필요한 항목 (지금은 캡처 불가)

| 콘솔 화면 | 막힌 이유 | 필요한 변경 |
|---|---|---|
| 애널리틱스 → Custom Definitions (사용자 속성) | `FirebaseAnalyticsTraceDestination`이 `TraceAnalyticsDestination`만 채택. `Analytics.setUserID`/`setUserProperty` 호출 없음 | 어댑터에 `TraceUserContextDestination` 채택 추가 |
| 애널리틱스 → Audiences | 이벤트는 도착하나 오디언스 미정의 | 콘솔에서 정의만 하면 됨 (코드 변경 없음) |
| BigQuery 연결 | Spark 요금제 | Blaze 업그레이드 필요 |
| Crashlytics → ANR/지연 | 메인 스레드 블로킹 시나리오 없음 | 데모 액션 추가 필요 |

Phase 5는 캡처 대상이 아니라 **후속 작업 목록**입니다. 사용자 속성 캡처까지 원하면 어댑터 확장을 먼저 진행하세요.

---

## 캡처 진행 상황 (2026-08-26 기준)

확보:

- [x] `01-debugview-event-stream.png`
- [x] `02-debugview-event-parameters.png` — `uikit_alert_presented` / `alert_id = demo_confirmation`
- [x] `04-realtime-events-and-screens.png` — 화면별 조회수 + 이벤트별 카운트
- [x] `05-crashlytics-nonfatal-issues.png` — `FeatureLabDemoError` / `PaymentScenarioError` 타입별 분리
- [x] `06-crashlytics-breadcrumb-logs.png`
- [x] `07-crashlytics-keys.png` — **마스킹 전**
- [x] `08-remoteconfig-parameters.png` — **마스킹 전**
- [x] `14-performance-custom-traces.png` — span duration이 0ms가 아님을 증명
- [x] `17-performance-network-requests.png` — **마스킹 전**

남음:

- [ ] 03 (checkout 여정 DebugView), 09~11 (Remote Config 적용·diff)
- [x] `12-crashlytics-fatal-issue.png` — `__debug_main_executable_dylib_entry_point` / SIGTRAP
- [x] `12b-crashlytics-fatal-stacktrace.png` — 프레임 1이 `CrashDemoViewModel.swift:178` / `triggerRealCrash(contextID:)`로 심볼화. dSYM 업로드 성공의 결정적 증거
- [x] `13-crashlytics-dsym-status.png` — 새 빌드 UUID 2개 `업로드됨`, 과거 크래시 UUID 5개는 `누락(필수)` 잔존
- [ ] 15 · 16 · 18 (Performance 상세·화면 렌더링·앱 시작)
- [ ] 19 ~ 24 — 24시간 집계 대기
- [ ] 전 이미지 마스킹 적용
- [ ] README에 섹션 추가 및 이미지 경로 연결
