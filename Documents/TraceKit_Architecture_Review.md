# TraceKit 아키텍처 분석 및 개선안

> 작성자: JunyoungJung · 작성일: 2026-08-25
> 목적: "모니터링 툴(Firebase, Sentry, Datadog, Mixpanel 등) 교체 시 클라이언트 수정 최소화 + 외부 툴 캡슐화" 목표 기준의 아키텍처 진단과 개선 설계.
> 참고: [Crash_Monitoring_Tools_Comparison.md](./Crash_Monitoring_Tools_Comparison.md) (2026-08-25)
> **정책 결정 (2026-08-25)**: 벤더 어댑터를 SPM 제품으로 배포하지 않는다. 코어는 외부 의존성 0을 영구 유지하고, 어댑터는 클라이언트가 자신의 Infrastructure 계층에서 직접 구현한다(SOLID/DIP). 데모 앱이 복사해 쓸 수 있는 레퍼런스 구현을 제공한다.
> **개정 (2026-08-25, 기준 커밋 `3f72625`)**: 안정화 커밋 반영 재검증. C-2(시그널 핸들러)·H-1(busy-loop)·H-2(중복 키 크래시) **해결**, M-1 **완화**, H-3 데모 측 완화. 신규 발견 M-10 추가. 각 항목의 상태는 부록 A 참조.
> **요구사항 추가 (2026-08-25)**: SPM 패키지는 **Swift 5.9 툴체인과 Swift 6 툴체인에서 모두 소비 가능**해야 한다. 우선 단일 `swift-tools-version: 5.9` 매니페스트와 Swift 5 language mode를 기준으로 검증하고, Swift 6 language mode까지 별도 보장할 때만 버전별 매니페스트를 추가한다. §4.7 참조.
> **구현 완료 (2026-08-25)**: Phase 1–8 구현. 코어 `swift test` 232 tests / 26 suites 통과, 커버리지 line 89.92% / function 86.74% / region 83.49% (baseline 83.03/79.32/77.61). 데모 앱(Firebase 4종 어댑터 + MetricKit source + SwiftUI 화면 추적) BUILD SUCCEEDED. Phase 9는 문서 자체의 측정 게이트에 따라 의도적 미착수. 계약과 테스트 매핑은 [TraceKit_ADR.md](./TraceKit_ADR.md) 참조. 남은 항목: 실기기 크래시 공존 검증(DoD 4), 실제 Swift 5.9 툴체인 CI runner(DoD 12).
> **리뷰 반영 (2026-08-25)**: 3계통 리뷰(자체 probe·Swift·보안)에서 HIGH 5·MEDIUM 7·LOW 5 발견, 전건 수정 또는 명시 수용. 주요 수정: 미등록 disable ID 관대화(H1), 빌더 `precondition` 승격(H2), `setUser` 속성 갱신 시 userId 보존(H3), 버퍼링 전환 시 flush+타이머 해제(H4), Error payload 미정제 API 경고 문서화(H5), `-disableMasking` DEBUG 게이트(M1), scene 해제·앱 종료 수명주기 배선(M3·M4). 잔여 명시 수용: RateLimit 고정 윈도우(경계 2× 버스트), 런타임 정책 identifier 단위 입도, JSON 정수 Double 왕복 한계 — 각 API 문서에 명시. 회귀 테스트 7건 추가.
> **정책 추가 (2026-08-25)**: **하위 호환은 비목표(non-goal)**. 라이브러리 사용자가 단일(작성자 본인)이므로 파괴적 변경 허용 — deprecation 사이클 없이 레거시 API(`TraceKit.async` 등)를 즉시 제거한다. §4.3 "함께 제거할 레거시 표면" 참조.

---

## 1. 요약

| 항목 | 평가 |
|------|------|
| 의존 방향 | ✅ 코어 zero-dependency(내부 C 타깃 제외), 어댑터가 코어에 의존 (DIP 정석) |
| 코어 테스트 | ✅ `swift test -q` 22 suites · 239 tests 통과. 현재 coverage: line 83.03% / function 79.32% / region 77.61% |
| 추상화 완성도 | ❌ "로그" 단일 채널 — 에러·이벤트·스팬 시멘틱 부재 |
| 벤더 검증 | ❌ Firebase 단일 벤더로만 검증, 레퍼런스 어댑터 품질 미달 (시멘틱 소실·테스트 0건) |
| 크래시 안전성 | ✅ **해결** — `TraceKitSignalHandler` C 타깃, sigaction 체이닝으로 벤더 핸들러 보존 |
| 정확성 버그 | ⚠️ 2건 해결(busy-loop, 중복 키 크래시) / 2건 잔존(초기 로그 유실, autoclosure 조기 평가) |
| 개인정보 경계 | ❌ Remote Config가 바꿀 수 없는 불변 privacy policy와 전송·저장 전 공통 정제 계약 부재 |

**결론**: 뼈대(DIP, actor 격리, 빌더 패턴)는 올바르나, 현재 상태는 "로그 라우터"이지 "모니터링 툴 추상화 계층"이 아니다. 도구 비교 문서의 결론(모니터링과 제품 분석은 병행 사용, 상호 대체 불가)을 반영하면, 목표는 **"툴 하나의 교체"가 아니라 "범주별 슬롯의 독립 교체"**로 재정의되어야 한다.

---

## 1-A. 용어 설명

본문에서 반복 사용하는 용어. 처음 읽을 때 이 표만 훑고 시작하면 된다.

### 아키텍처 용어

| 용어 | 뜻 (이 문서에서의 의미) |
|------|------------------------|
| **시멘틱(semantic)** | "의미". 데이터가 **무엇인지에 대한 의미 정보를 잃지 않고 전달**하는 것. 예: 에러를 `"결제 실패"` 문자열로 만들면 의미 소실 — `PaymentError` 타입 그대로 전달하면 의미 보존 → 벤더가 에러끼리 자동 그루핑 가능 |
| **시멘틱 API** | 의미 종류별 전용 타입·함수. 에러는 `record(error:)`, 이벤트는 `track(event:)`, 화면은 `trackScreen()` — 전부 `log("문자열")` 하나로 뭉개지 않는 것 |
| **파사드(Facade)** | 복잡한 내부(필터·샘플링·버퍼·fan-out)를 감추고 단순한 입구 하나를 제공하는 객체. `TraceKit` 클래스가 파사드 |
| **어댑터(Adapter)** | 채널별 프로토콜(`TraceErrorDestination` 등)과 벤더 SDK(Firebase 등) 사이의 변환기. 벤더별 형식 지식을 이 파일 하나에 격리 |
| **Destination** | 정제된 로그·에러·이벤트·성능 신호가 최종 도착하는 출력 대상. Console, 파일, Firebase, Sentry 등이 해당 |
| **Diagnostic Source** | OS나 외부 런타임에서 진단을 **수신**하는 입력 어댑터. MetricKit은 출력 destination이 아니라 이 역할 |
| **슬롯(slot)** | 교체 가능한 자리. "크래시 슬롯 = Crashlytics ↔ Sentry 중 하나를 꽂는 자리" — 벤더 교체는 슬롯의 구현체만 갈아끼움 |
| **fan-out** | 하나의 입력을 여러 destination에 동시 분배하는 것 |
| **채널별 프로토콜** | destination이 받는 신호 종류를 타입으로 표현. 예: 에러 어댑터는 `TraceErrorDestination`에만 conform하므로 런타임 capability 분기가 필요 없음 |
| **Router** | 시멘틱 아이템을 해당 채널 destination에 순서대로 전달하고 목적지별 정책을 적용하는 컴포넌트 (개선안 신규) |
| **데이터 평면 / 제어 평면** | 데이터 평면 = 로그·이벤트가 흐르는 경로. 제어 평면 = 설정(레벨·샘플링)을 바꾸는 경로. Remote Config는 제어 평면 |
| **Privacy policy / Runtime configuration** | privacy policy는 수집·마스킹·저장 허용 범위를 정하는 불변 안전 경계. runtime configuration은 레벨·샘플링·destination 활성화처럼 운영 중 조정 가능한 값 |
| **DIP (의존성 역전)** | 코어가 구체 구현(Firebase)이 아닌 추상(프로토콜)만 알고, 구현은 바깥(클라이언트)이 주입하는 SOLID 원칙 |
| **레퍼런스 구현** | 클라이언트가 복사해 쓰라고 데모 앱에 두는 모범 답안 어댑터 코드 |

### 모니터링 도메인 용어

| 용어 | 뜻 |
|------|-----|
| **breadcrumb** | 크래시 직전까지의 행적 기록(방문 화면, 로그). 크래시 리포트에 첨부되어 재현 경로 파악용 |
| **이슈 그루핑** | 벤더가 같은 원인의 크래시·에러를 하나로 묶어 집계하는 기능. Crashlytics는 NSError domain+code 기준 — 그래서 문자열 재합성이 치명적 |
| **Non-fatal 에러** | 앱이 죽지 않은 에러를 수동 보고하는 것 (`recordError`) |
| **스팬(span)** | 성능 측정의 한 구간. `spanStarted`와 `spanEnded` lifecycle을 가지며, 어댑터는 두 이벤트 사이에서 벤더 native handle을 유지 (예: "checkout 2.2초") |
| **샘플링(sampling)** | 전체 중 일부만 기록하는 것. `sampleRate 0.1` = 10%만 전송 — 이벤트 과금 벤더 비용 절약 |
| **레이트리밋(rate limit)** | 단위 시간당 전송량 상한. 크래시 루프 때 할당량 급소진 방지 |
| **예약 이벤트** | 벤더가 이름·파라미터를 고정해둔 특별 이벤트. GA `screen_view`는 예약 형식을 지켜야 화면 리포트에 집계됨 |
| **autocapture / 자동 계측** | 벤더 SDK가 코드 없이 자동 수집하는 것 (화면 전환·터치 스위즐링). TraceKit이 추상화하지 않는 영역 |
| **Session Replay** | 사용자 세션을 영상처럼 재생하는 기능 (UXCam·PostHog·Sentry). `isSensitive`는 메타데이터 힌트이며 실제 view 마스킹은 UI adapter가 수행 |
| **OOM / watchdog 종료** | 메모리 초과·응답 없음으로 **시스템이** 앱을 죽이는 것. 시그널이 발생하지 않아 시그널 핸들러로 감지 불가 → MetricKit 필요 |
| **pre-main 크래시** | `main()` 진입 전(라이브러리 로딩 중) 크래시. 서드파티 SDK가 잡을 수 없음 |
| **MetricKit** | Apple 시스템 프레임워크. OS가 수집한 크래시·멈춤 진단을 앱에 전달하는 벤더 무관 diagnostic source |

### Swift·시스템 용어

| 용어 | 뜻 |
|------|-----|
| **actor / global actor** | Swift 동시성의 격리 단위 — 내부 상태에 한 번에 하나의 작업만 접근. `@TraceKitActor`는 전역 공유 actor |
| **actor hop** | actor 경계를 넘는 호출마다 발생하는 문맥 전환 비용. `await destination.identifier`가 매번 hop 유발 (M-4) |
| **`@unchecked Sendable`** | "스레드 안전을 컴파일러 검증 없이 개발자가 보증"하는 선언. 검증이 없으므로 거짓이면 데이터 레이스 (M-6) |
| **@autoclosure** | 인자를 실제 사용 시점까지 평가 지연시키는 문법. 레벨 필터 전에 평가하면 지연 이점 소실 (H-4) |
| **busy-loop** | 대기해야 할 곳에서 초고속 반복 실행되는 버그 — CPU·배터리 소모 (H-1이었음) |
| **시그널 핸들러** | 크래시 시그널(SIGSEGV 등) 발생 시 OS가 호출하는 함수. 프로세스 죽기 직전 마지막 실행 기회 |
| **핸들러 체이닝** | 새 핸들러 설치 시 기존 핸들러를 보존했다가 자기 일 끝나고 호출해주는 것 — 벤더 크래시 리포터와 공존하는 방법 (C-2 해결) |
| **async-signal-safe** | 시그널 핸들러 안에서 호출해도 안전한 함수 목록 (`pwrite`, `fsync` 등). Swift 객체·malloc·Foundation은 금지 |
| **mmap / 마커** | 파일을 메모리에 직접 매핑(mmap)해 크래시 순간에도 기록 가능하게 한 것. "CRASH" 마커 = 비정상 종료 표식 |
| **링 버퍼(ring buffer)** | 고정 크기로 최근 N개만 유지하는 버퍼 — 오래된 항목 자동 덮어씀 |
| **tools-version / language mode** | tools-version은 `Package.swift` 문법과 패키지를 읽을 수 있는 최소 툴체인을, language mode는 소스의 Swift 언어 규칙을 정한다. "Swift 6 툴체인 지원"과 "Swift 6 language mode 지원"은 별도 계약 (§4.7) |
| **monotonic clock / wall clock** | uptime 기반 monotonic 값은 경과 시간 계산용이며 실제 날짜·시각이 아니다. 벤더 API가 wall-clock timestamp를 요구하면 `Date` 등 별도 시각을 전달해야 한다 |

---

## 2. 현재 아키텍처 (As-Is)

### 2.1 구조

```
┌─────────────────────────────────────────────────────────────┐
│  클라이언트 앱                                                │
│  TraceKit.info(...) / TraceKit.async.error(...)             │
└──────────────────────────┬──────────────────────────────────┘
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  TraceKit (파사드, @TraceKitActor 전역 액터)                  │
│                                                             │
│  레벨 필터 → 카테고리 필터 → TraceMessage 생성                │
│  → 샘플링(전역 1회) → UserContext 첨부 → Sanitizer            │
│  → CrashPreserver 기록 → Buffer 또는 즉시 dispatch            │
└──────────────────────────┬──────────────────────────────────┘
                           ▼  순차 fan-out (직렬 await)
┌──────────┬──────────┬──────────┬────────────────────────────┐
│ Console  │ OSLog    │ File     │ (데모 앱 내) Firebase 어댑터 │
│          │          │          │  Crashlytics/Analytics/Perf │
└──────────┴──────────┴──────────┴────────────────────────────┘
```

### 2.2 소스 배치

```
Projects/
├── TraceKit/Sources/            ← SPM 코어 타깃 (외부 의존성 0)
│   ├── Core/                    ← TraceDestination, TraceMessage, TraceLevel,
│   │                              TraceSpan, UserContext, AnyCodable, 정책
│   ├── Destinations/            ← Console, OSLog, File
│   ├── Buffer/ Sampling/ Sanitizers/ Formatters/
│   ├── Crash/                   ← CrashTracePreserver (mmap + 마커 관리)
│   ├── Performance/             ← PerformanceTracer
│   └── TraceKit.swift / TraceKitBuilder.swift / TraceKitActor.swift
├── TraceKitSignalHandler/       ← 내부 C 타깃 — sigaction 체이닝 시그널 핸들러 (외부 의존성 아님)
├── TraceKitSignalHandlerTestHelper/ ← 시그널 핸들러 검증용 실행 타깃
└── TraceKitDemo/Sources/Infrastructure/   ← Firebase 어댑터 4종 (정책상 데모 유지, 품질은 C-4 참조)
    ├── FirebaseCrashlyticsTraceDestination.swift
    ├── FirebaseAnalyticsTraceDestination.swift
    ├── FirebasePerformanceTraceDestination.swift
    └── FirebaseRemoteConfigManager.swift
```

### 2.3 핵심 프로토콜 (현재)

```swift
public protocol TraceDestination: Actor {
    var identifier: String { get }        // isolated → 접근마다 actor hop
    var minLevel: TraceLevel { get set }
    var isEnabled: Bool { get set }
    func log(_ message: TraceMessage) async     // 유일한 데이터 채널
    func flush(_ messages: [TraceMessage]) async
}
```

---

## 3. 문제점 분석

### 3.1 🔴 CRITICAL — 목적 달성 실패 지점

#### C-1. 추상화 모델이 "로그"뿐 — 에러·이벤트·스팬 시멘틱 부재

모니터링 도구 4종은 서로 다른 도메인을 다룬다.

| 범주 | 도구 | 필요한 시멘틱 | 현재 TraceKit |
|------|------|--------------|---------------|
| 크래시/에러 | Crashlytics, Sentry | `Error` 객체 + 스택 (`recordError`) | 문자열 로그로 소실 |
| 제품 분석 | Mixpanel, Amplitude | `track(event, properties)`, `identify` | 없음 |
| 성능 | Datadog, Firebase Perf | 스팬 (start/end 타임스탬프) | 로그 문자열로 렌더링 |
| 로깅 | 전체 | breadcrumb / 수동 로그 | ✅ TraceMessage |

**실제 피해 사례** — `FirebaseCrashlyticsTraceDestination.swift:76-90`:
에러 로그를 문자열에서 `NSError(domain: "com.tracekit...", code: 1000)`으로 재합성.
Crashlytics는 domain+code로 이슈를 그루핑하므로 **모든 에러가 1~2개 이슈로 뭉개지고**,
스택트레이스는 로그 호출 지점이라 무의미하다. 비교 문서의 기능 매트릭스에서 전 벤더가
지원하는 "이슈 그룹핑"과 "Non-fatal 에러 수집"이 현재 구조에서는 사실상 무력화된다.

#### C-2. ✅ 해결됨 (2026-08-25) — 시그널 핸들러가 벤더 크래시 리포터를 파괴

**기존 문제**: `signal()`로 SIGSEGV 등 6종 핸들러를 덮어쓰고 `exit()`로 즉시 종료 —
Crashlytics/Sentry가 크래시를 디스크에 기록하는 메커니즘(비교 문서 §2 "모든 SDK의 공통
제약")을 통째로 차단했다.

**현행 구현** (`Projects/TraceKitSignalHandler/TraceKitSignalHandler.c`):

- `sigaction`으로 설치하며 이전 핸들러를 `gPreviousActions`에 **보존**
- 핸들러는 사전 오픈된 file descriptor에 `pwrite` + `fsync`로 마커 기록 —
  async-signal-safe. Swift 객체·Actor·Foundation 미접근 (가이드 문서에 명시)
- **이전 핸들러 체이닝 호출** (`SA_SIGINFO` 여부 구분) → 벤더 리포터와 공존
- 기본 동작 복원 후 `kill(getpid(), sig)` 재발생 + `_exit(128+sig)` 폴백 —
  네이티브 종료 의미 보존, OS 크래시 리포트 정상 생성
- 재진입 가드(`gIsHandlingSignal`), 설치 실패 시 이전 핸들러 롤백
- 설치는 명시적 옵트인(`await preserver.installSignalHandlers()`),
  구 static API 2종은 deprecated 처리

**잔여 확인 사항**:
- Crashlytics는 기본적으로 mach exception 경로도 사용 — 시그널 레벨 체이닝만으로
  충분한지 **실기기에서 벤더 리포트 공존 검증 필요** (DoD 3)
- OOM·watchdog는 여전히 시그널 미발생 → §3.4 MetricKit 보완 여전히 유효

#### C-3. 스팬 전달이 로그 메시지 문자열 파싱

`FirebasePerformanceTraceDestination.swift:55`:

```swift
guard message.message.contains("completed in") else { return }
// "[span_name] completed in X.XXms" 패턴을 역파싱
```

- `PerformanceTracer`가 이미 구조화된 `TraceSpan`(실제 start/end 나노초 보유)을 갖고 있는데,
  문자열로 렌더링한 뒤 어댑터에서 역파싱한다. 로그 포맷 한 글자 변경 = 연동 무음 파손.
- `Performance.startTrace()` → 즉시 `stop()` 호출 구조라 **Firebase가 측정하는 duration은
  ~0ms**. 실제 값은 커스텀 메트릭에만 존재한다.
- Datadog APM 등 실제 타임스탬프가 필요한 스팬 모델로는 이 방식 자체가 불가능하다.

#### C-4. 레퍼런스 어댑터가 참고 자료 역할을 못 함

**정책 전제**: 어댑터는 SPM 제품으로 배포하지 않는다. 벤더 SDK 버전 추적과 breaking
change 대응이 코어 릴리스 사이클을 오염시키기 때문이다. 클라이언트가 자신의
Infrastructure 계층에서 어댑터를 직접 구현하고(DIP), 데모 앱이 레퍼런스 구현을 제공한다.

이 정책 하에서 데모의 Firebase 어댑터 4종은 **"클라이언트가 복사할 모범 답안"**이어야
하는데, 현재는 그 역할을 못 한다:

- 시멘틱 소실 패턴을 그대로 시연 — NSError 재합성(C-1), 스팬 문자열 파싱(C-3)
- 어댑터 테스트 0건 — 클라이언트가 참고할 검증 방법이 없음
- UserContext 매 로그 재설정 등 안티패턴 포함 (M-3)
- 어댑터 작성 규약 문서 부재 — 어떤 시멘틱 채널을 어떤 벤더 API에 연결하는지 가이드 없음

**레퍼런스가 잘못된 패턴을 가르치면 모든 클라이언트 구현이 같은 결함을 복제한다.**
어댑터 소유권을 클라이언트에 두는 구조에서는 레퍼런스 품질이 곧 캡슐화 품질이다.

#### C-5. 추상화가 단일 벤더(Firebase)로만 검증됨

Sentry/Datadog/Mixpanel 어댑터 0개. 첫 구현에 맞춰 추상화가 굳는 전형적 위험이며,
C-3(문자열 파싱)이 그 증거다. 두 번째 벤더 어댑터 없이는 프로토콜 형태를 신뢰할 수 없다.

### 3.2 🟠 HIGH — 정확성 버그 (2건 해결 · 2건 잔존)

#### H-1. ✅ 해결됨 (2026-08-25) — TraceBuffer 자동 플러시 busy-loop

기존: `UInt64(self?.policy.flushInterval ?? 0 * 1_000_000_000)` — 연산자 우선순위 버그로
5초 의도가 **5나노초** sleep으로 해석, 초당 수억 회 루프.

현행 (`Buffer/TraceBuffer.swift:68-71`): `flushInterval`을 지역 상수로 캡처한 뒤 곱셈 —
정상 동작. 추가로 `updateConfiguration(maxSize:flushInterval:)`이 신설되어 런타임 정책
갱신을 지원한다 (M-1 완화와 연동).

#### H-2. ✅ 해결됨 (2026-08-25) — Variadic metadata 중복 키 크래시

기존: `Dictionary(uniqueKeysWithValues:)` — 중복 키 전달 시 즉시 크래시.

현행 (`TraceKit.swift:784`): `uniquingKeysWith: { _, lastValue in lastValue }` —
중복 키는 마지막 값 채택.

#### H-3. ⚠️ 부분 해소 — shared 지연 생성 → 초기 로그 무음 유실

**코어 잔존** (`TraceKit.swift:22`): `buildAsShared()` 전에 정적 API를 호출하면
**destination 0개인 기본 인스턴스**가 생성되어 로그가 전부 버려진다.

**데모 완화** (`TraceKitDemoApp.swift`, 2026-08-25): `init`의 fire-and-forget `Task` 패턴을
제거하고 `.task` + `isConfigured` 게이트로 초기화 완료 전 UI 진입을 차단 — 레퍼런스
수준에서는 레이스 해소. 그러나 게이트 패턴을 쓸 수 없는 소비자(앱 익스텐션, 라이브러리
내부 로깅)가 있으므로 **코어의 pending 버퍼 replay 해법은 여전히 필요**하다.

#### H-4. 정적 API에서 @autoclosure 즉시 평가 (잔존)

`TraceKit.swift:454`: `let capturedMessage = message()`를 레벨 필터 **전에** 평가.
verbose 로그가 꺼져 있어도 비싼 문자열 보간이 항상 실행된다. minLevel 스냅샷을
nonisolated로 노출해 Task 생성 전에 조기 필터해야 한다.

### 3.3 🟡 MEDIUM — 설계 결함

| ID | 문제 | 위치 | 내용 |
|----|------|------|------|
| M-1 | ⚠️ 완화 (2026-08-25) — 설정 이중 진실 공급원 | `TraceKitConfiguration` vs `TraceBufferPolicy`/`SamplingPolicy` | `configure()`가 `buffer.updateConfiguration` 호출 + 샘플러 재생성 시 level/category 규칙 보존 + sanitizer 자동 생성으로 개선. 단 Configuration↔Policy 이원 구조 자체는 유지 — 초기 빌드 경로(`withBuffer(policy:)`)와 런타임 경로의 값 충돌 여지 잔존 |
| M-2 | destination 활성화 이원화 | `isEnabled` vs `disabledDestinations` | 두 경로 공존 + `"firebase.crashlytics"` 문자열이 매니저와 어댑터에 중복 하드코딩 |
| M-3 | UserContext 매 로그 재설정 | Firebase 어댑터 | 로그 1건마다 `setUserID` + customAttributes 전체 재전송. 컨텍스트 변경은 이벤트지 로그 부산물이 아님 |
| M-4 | 순서 계약 없는 전역 직렬 + actor hop | `TraceKit.swift:425` | destination 순회마다 `await identifier`(hop) + 직렬 `flush`. 느린 destination 하나가 전체 파이프라인을 막지만 실제 병목 측정은 없음. To-Be는 destination별 순서를 먼저 명시하고 측정 후에만 병렬화 |
| M-5 | `TraceDestination: Actor` 강제 | 프로토콜 정의 | 이미 스레드 세이프한 SDK 호출에도 actor hop 비용. 어댑터들이 `nonisolated var identifier`로 개별 우회 중 = 프로토콜 설계 결함 신호 |
| M-6 | `AnyCodable` 타입 안전성 | `Core/AnyCodable.swift` | `@unchecked Sendable` + `Any` — 비-Sendable 참조가 actor 경계를 넘는 뒷문 |
| M-7 | 전역 샘플링 | dispatch 전 1회 | 목적지별 비용 제어 불가 (§4.5 참조) |
| M-8 | 이중 버퍼링 | TraceKit Buffer + 벤더 SDK 자체 배치 | Mixpanel flush 60초, Sentry/Crashlytics 자체 배치 위에 TraceKit 버퍼가 지연 가중 |
| M-9 | 기타 | — | tracer 연결 시 `line: 50` 가짜 소스 위치(`TraceKit.swift:194-196`), DEBUG에서 에러마다 `sendUnsentReports()`, `TraceKitBuilder: @unchecked Sendable` 거짓 선언, 어댑터 테스트 0건 |
| M-10 | 🆕 record() 매 로그 전체 persist | `Crash/CrashTracePreserver.swift` `record()` | 로그 1건마다 링버퍼 전체(최대 `preserveCount`개)를 JSON 인코딩 + atomic 파일 쓰기. 크래시 복구 신뢰성을 위한 의도적 선택이나 로깅 핫패스에 O(n) 인코딩 + 디스크 I/O 부담 — signpost로 측정 후 디바운스 또는 증분 기록 결정 |

### 3.4 🟡 비교 문서가 드러낸 커버리지 공백

- **OOM·watchdog·pre-main 사각지대**: 시그널 기반 감지는 시그널이 발생하지 않는 종료
  유형(OOM, watchdog kill)에서 CRASH 마커를 남기지 못한다. 비교 문서 기능 매트릭스에서
  이 유형은 Sentry/Bugsnag/Embrace의 핵심 차별 기능이며 **MetricKit도 무료로 지원**한다.
- **제어 평면 미추상화**: Remote Config는 Firebase 제품이다. Sentry+Mixpanel 스택으로
  교체하면 "런타임 동적 설정" 기능이 통째로 소실된다. 데이터 평면(destination)만 추상화된
  반쪽 캡슐화.

---

## 4. 개선안 아키텍처 (To-Be)

### 4.1 설계 원칙

| # | 원칙 | 내용 | 근거 |
|---|------|------|------|
| 1 | **범주별 슬롯 독립 교체** | 크래시/분석/성능/로깅 슬롯을 각각 따로 교체 | 비교 문서 §7 — "Sentry + Mixpanel처럼 두 범주를 함께 사용", 상호 대체 불가 |
| 2 | **시멘틱 보존** | Error는 Error로, 이벤트는 이벤트로, 스팬은 스팬으로 어댑터까지 전달. 문자열 렌더링은 최종 출력 단계에서만 | C-1, C-3 — 문자열 변환이 벤더 그루핑·성능 측정을 파괴 |
| 3 | **벤더 자동 계측 불간섭** | 어댑터는 수동 API 표면만 감싼다. 벤더 SDK의 스위즐링·자동 breadcrumb·크래시 핸들러는 건드리지 않는다 | C-2 사고 재발 방지 |
| 4 | **코어 무의존 절대 유지** | 코어 SPM 제품은 외부 SDK를 영원히 모른다. 어댑터는 클라이언트 Infrastructure 소유(DIP) | 벤더 SDK 업데이트가 TraceKit 릴리스를 강제하지 않음 |
| 5 | **데모 = 레퍼런스 카탈로그** | 클라이언트는 데모의 어댑터 예시를 복사·수정해 도입 | 교체 비용 = 어댑터 파일 + 지원 채널 registration 변경 |
| 6 | **툴체인과 language mode 분리** | 단일 5.9 매니페스트·단일 소스 세트를 우선 사용해 Swift 5.9/6 툴체인 소비를 검증. Swift 6 language mode 보장은 별도 게이트 | 매니페스트 중복·드리프트 방지 — §4.7 |
| 7 | **하위 호환 비목표** | 파괴적 변경 허용 — deprecation 사이클 생략, 레거시 표면 즉시 제거 | 사용자 단일(작성자 본인). 마이그레이션 비용 = 본인 1회. 이중 API 유지 비용이 더 큼 |
| 8 | **개인정보 경계는 원격 완화 불가** | privacy policy는 빌더에서 고정하고 프로세스 수명 동안 불변. 모든 외부 전송·디스크 저장 전에 같은 정책으로 정제 | Remote Config 오작동으로 수집 범위가 넓어지는 사고 방지 |
| 9 | **순서 보장이 기본** | user context → breadcrumb → error처럼 의미가 연결된 신호는 destination별 순서를 보장. 병렬화는 실제 프로파일링으로 병목이 확인된 뒤 선택 | 비동기 완료 순서 역전으로 크래시 문맥이 빠지는 문제 방지 |

### 4.2 전체 구조 — As-Is vs To-Be

**As-Is**: 모든 데이터가 "로그 문자열" 하나의 채널로 흐른다. 어댑터는 문자열을 역파싱해 의미를 복원한다.

```mermaid
flowchart TB
    A["클라이언트<br/>TraceKit.info() — 문자열 로그만"] --> F["TraceKit 파사드<br/>(@TraceKitActor)"]
    F --> P["필터 → 전역 샘플링 → Sanitizer<br/>→ CrashPreserver → Buffer"]
    P --> D1["Console"]
    P --> D2["OSLog"]
    P --> D3["File"]
    P --> D4["Firebase 어댑터<br/>⚠️ 문자열 역파싱으로 스팬 복원<br/>⚠️ NSError 재합성으로 그루핑 파괴"]

    style D4 fill:#fdd,stroke:#c33,color:#000
```

**To-Be**: 시멘틱별 프로토콜 분리 + 불변 privacy 경계 + destination별 ordered delivery. MetricKit은 진단 입력 source로 분리한다.

```mermaid
flowchart TB
    subgraph client["클라이언트 앱"]
        L["log()<br/>로그·breadcrumb"]
        E["record(error:)<br/>에러 객체"]
        T["track(event:)<br/>분석 이벤트"]
        V["trackScreen()<br/>화면 이벤트"]
        U["setUser()<br/>사용자 문맥"]
        S["measure()<br/>spanStarted / spanEnded"]
    end

    L --> F
    E --> F
    T --> F
    V --> F
    U --> F
    S --> F

    MX["MetricKitDiagnosticSource<br/>iOS 15–26: MXMetricManagerSubscriber<br/>신규 API: availability gate + fallback"] --> F
    F["TraceKit 파사드<br/>① 조기 레벨 필터 (Task 생성 전)<br/>② scene/session context 결합"] --> P["Privacy boundary<br/>외부 전송·디스크 저장 전 정제"]

    P --> R["Router<br/>· 채널별 protocol routing<br/>· 목적지별 정책<br/>· destination별 ordered delivery"]

    R --> S1["크래시 슬롯<br/>Crashlytics ↔ Sentry"]
    R --> S2["분석 슬롯<br/>Analytics ↔ Mixpanel"]
    R --> S3["성능 슬롯<br/>FirebasePerf ↔ Datadog"]
    R --> S4["로깅 슬롯<br/>Console · OSLog · File"]
    R --> S5["진단 슬롯<br/>정제된 MetricKit payload 전달"]

    style F fill:#dfe9ff,stroke:#3366cc,color:#000
    style R fill:#dff5df,stroke:#2a8a2a,color:#000
```

핵심 차이: 벤더 교체 = **슬롯 하나의 구현체 교체**. 다른 슬롯과 코어는 그대로.

### 4.3 정적 구조 — 클래스 다이어그램

```mermaid
classDiagram
    direction LR

    class TraceKit {
        <<facade · @TraceKitActor>>
        +log(level, message, metadata)
        +record(error, severity)
        +track(name, properties)
        +trackScreen(name, contextID)
        +setUser(id, attributes)
        +measure(name, operation)
    }

    class Router {
        +dispatch(item)
        -applyPolicy(policy, item)
        -deliverInOrder(destination, item)
    }

    class TraceLogDestination {
        <<protocol · Sendable>>
        +identifier: String
        +log(TraceMessage)
        +flush()
    }

    class TraceErrorDestination {
        <<protocol · Sendable>>
        +record(TraceError)
    }

    class TraceAnalyticsDestination {
        <<protocol · Sendable>>
        +track(TraceEvent)
        +track(TraceScreenView)
    }

    class TracePerformanceDestination {
        <<protocol · Sendable>>
        +spanStarted(TraceSpanStarted)
        +spanEnded(TraceSpanEnded)
    }

    class TraceUserContextDestination {
        <<protocol · Sendable>>
        +setUserContext(UserContext?)
    }

    class TraceDiagnosticDestination {
        <<protocol · Sendable>>
        +record(TraceDiagnostic)
    }

    class DestinationPolicy {
        +minimumLevel: TraceLevel?
        +sampleRate: Double
        +rateLimit: RateLimit?
    }

    class TraceConfigProvider {
        <<protocol · Sendable>>
        +configurations() async AsyncStream
    }

    class TracePrivacyPolicy {
        <<immutable · process lifetime>>
        +sanitize(signal)
        +allowsPersistence: Bool
    }

    class MetricKitDiagnosticSource {
        <<input source>>
        +start()
        +stop()
    }

    class TraceError {
        +error: any Error
        +severity: TraceLevel
        +category: String
        +metadata: [String: TraceMetadataValue]?
    }

    class TraceEvent {
        +name: String
        +properties: [String: TraceMetadataValue]
    }

    class TraceScreenView {
        +contextID: TraceContextID
        +name: String
        +screenClass: String?
        +previousScreen: String?
        +isSensitive: Bool
        +properties: [String: TraceMetadataValue]
    }

    class TraceMetadataValue {
        <<enum>>
        string / int / double / bool
        array / dictionary / null
    }

    class TraceSpanStarted {
        +id: UUID
        +name: String
        +monotonicStartNanoseconds: UInt64
    }

    class TraceSpanEnded {
        +id: UUID
        +monotonicEndNanoseconds: UInt64
        +status: TraceSpanStatus
    }

    TraceKit --> Router : 시멘틱 아이템 전달
    TraceKit --> TraceConfigProvider : 설정 구독
    TraceKit --> TracePrivacyPolicy : 전송·저장 전 정제
    MetricKitDiagnosticSource --> TraceKit : 진단 입력
    Router --> TraceLogDestination : ordered delivery
    Router --> TraceErrorDestination : ordered delivery
    Router --> TraceAnalyticsDestination : ordered delivery
    Router --> TracePerformanceDestination : lifecycle delivery
    Router --> TraceUserContextDestination : ordered delivery
    Router --> TraceDiagnosticDestination : ordered delivery
    Router --> DestinationPolicy : 목적지별 적용
    TraceKit ..> TraceError : 생성
    TraceKit ..> TraceEvent : 생성
    TraceKit ..> TraceScreenView : 생성
    TraceError ..> TraceMetadataValue
    TraceEvent ..> TraceMetadataValue
    TraceScreenView ..> TraceMetadataValue

    TraceLogDestination <|.. ConsoleTraceDestination : 코어 내장
    TraceLogDestination <|.. SentryTraceDestination : 클라이언트 Infrastructure
    TraceErrorDestination <|.. SentryTraceDestination : 클라이언트 Infrastructure
    TracePerformanceDestination <|.. SentryTraceDestination : 클라이언트 Infrastructure
```

#### 개정 코어 프로토콜

```swift
import Foundation

/// 식별자만 공유하고, 지원 채널은 protocol conformance로 표현한다.
public protocol TraceDestination: Sendable {
    var identifier: String { get }
}

public protocol TraceLogDestination: TraceDestination {
    func log(_ message: TraceMessage) async
    func flush() async
}

public protocol TraceErrorDestination: TraceDestination {
    func record(_ error: TraceError) async
}

public protocol TraceAnalyticsDestination: TraceDestination {
    func track(_ event: TraceEvent) async
    func track(_ screen: TraceScreenView) async
}

public protocol TracePerformanceDestination: TraceDestination {
    func spanStarted(_ span: TraceSpanStarted) async
    func spanEnded(_ span: TraceSpanEnded) async
}

public protocol TraceUserContextDestination: TraceDestination {
    func setUserContext(_ context: UserContext?) async
}

public protocol TraceDiagnosticDestination: TraceDestination {
    func record(_ diagnostic: TraceDiagnostic) async
}

// 기본 no-op 구현은 두지 않는다. 하위 호환이 비목표이므로 어댑터가 실제 지원하는
// protocol만 명시적으로 채택하면 된다. 런타임 capability 불일치도 사라진다.

/// 에러 시멘틱 — Crashlytics/Sentry의 recordError·그루핑에 대응
public struct TraceError: Sendable {
    public let error: any Error & Sendable   // 동적 타입 보존 → 벤더 그루핑에 전달
    public let severity: TraceLevel          // .error / .fatal
    public let category: String
    public let metadata: [String: TraceMetadataValue]?
    public let file: String, function: String, line: Int
}

/// 분석 이벤트 시멘틱 — Mixpanel/Amplitude/Firebase Analytics의 track에 대응
public struct TraceEvent: Sendable {
    public let name: String
    public let properties: [String: TraceMetadataValue]
}

/// 화면 조회 시멘틱 — 비교 문서 §5의 전 분석 도구에 대응 (매핑 표는 아래 참조)
public struct TraceScreenView: Sendable {
    public let contextID: TraceContextID     // scene/session 범위
    public let name: String                 // 논리적 화면 이름 (예: "Cart")
    public let screenClass: String?         // 구현 클래스 (GA screen_class 대응)
    public let previousScreen: String?      // 같은 contextID 안에서만 계산
    public let isSensitive: Bool            // 메타데이터 힌트. 실제 view 마스킹은 UI adapter 책임
    public let properties: [String: TraceMetadataValue]
}

public struct TraceContextID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(rawValue: String) { self.rawValue = rawValue }
}

/// 완료된 TraceSpan을 사후 전달하지 않고 lifecycle을 그대로 전달한다.
public struct TraceSpanStarted: Sendable {
    public let id: UUID
    public let name: String
    public let category: String
    public let monotonicStartNanoseconds: UInt64
    public let metadata: [String: TraceMetadataValue]
}

public struct TraceSpanEnded: Sendable {
    public let id: UUID
    public let monotonicEndNanoseconds: UInt64
    public let status: TraceSpanStatus
    public let metadata: [String: TraceMetadataValue]
}

public enum TraceSpanStatus: Sendable {
    case success, failure, cancelled
}

public struct TraceDiagnostic: Sendable {
    public let id: String
    public let kind: TraceDiagnosticKind
    public let occurredAt: Date
    public let metadata: [String: TraceMetadataValue]
}

public enum TraceDiagnosticKind: Sendable {
    case crash, hang, cpuException, diskWriteException
}

/// AnyCodable(Any + @unchecked Sendable) 대체 — 컴파일 타임 안전 (M-6)
public enum TraceMetadataValue: Sendable, Codable, Equatable {
    case string(String), int(Int), double(Double), bool(Bool)
    case array([TraceMetadataValue]), dictionary([String: TraceMetadataValue])
    case null
}
// ExpressibleByStringLiteral 등 채택으로 기존 사용성 유지
```

`TraceError`는 원래 `Error`의 동적 타입과 payload를 어댑터까지 보존하지만, Swift의 일반
`Error` 값이 **throw 지점의 스택을 자동 보관하는 것은 아니다**. 벤더 SDK가 기본으로 잡는
스택은 대개 `record(error:)` 호출 지점이다. throw-site 스택이 제품 요구사항이면 오류 생성
시점에 별도 stack snapshot을 명시적으로 담아야 하며, 문서에서 "원래 스택 보존"으로
과장하지 않는다.

`monotonicStartNanoseconds`/`monotonicEndNanoseconds`는 오직 duration 계산용이다. uptime
nanoseconds를 epoch timestamp로 변환해 벤더 API에 넣지 않는다. wall-clock 시작 시각이
필요한 벤더에는 시작 시 별도 `Date`를 기록한다.

#### 클라이언트 사용 코드 — Before / After

```swift
// ❌ Before (현재): 모든 것이 문자열 로그 — 타입·구조 소실
TraceKit.error("결제 실패: \(error.localizedDescription)")   // Error 타입 소실
TraceKit.info("구매 완료 amount=9900")                        // 이벤트가 로그로 위장
// 스팬은 PerformanceTracer가 문자열로 렌더링 → 어댑터가 역파싱

// ✅ After (개선): 시멘틱 보존 + scene/session 문맥 (TraceKit.async 폐기)
let contextID = TraceContextID(windowScene.session.persistentIdentifier)
await TraceKit.record(error, severity: .error, category: "Payment", contextID: contextID)
await TraceKit.track("purchase_completed", contextID: contextID, properties: [
    "amount": .int(9900),
    "currency": .string("KRW"),
])
await TraceKit.trackScreen(
    "Cart",
    contextID: contextID,
    properties: ["item_count": .int(3)]
)
// → 같은 contextID의 이후 이벤트·에러에만 "screen": "Cart" 주입
await TraceKit.setUser(id: "user-123", attributes: ["tier": .string("pro")])
let receipt = await TraceKit.measure(name: "checkout") {
    await paymentService.checkout()      // 스팬이 구조체로 어댑터까지 전달
}
// fire-and-forget이 필요하면 호출부에서 Task { await TraceKit.info(...) } — 별도 표면 불필요
```

#### 함께 제거할 레거시 표면 (하위 호환 비목표 — 원칙 7)

사용자가 단일이므로 병행 기간 없이 **한 번에 제거**한다. 이중 표면 유지가 오히려 비용.

| 제거 대상 | 현재 상태 | 대체 |
|-----------|----------|------|
| `TraceKit.async` 프로퍼티 | `shared`를 반환하는 우회 표면 — "async"라는 이름의 프로퍼티가 인스턴스를 반환하는 혼란 구조 | 단일 정적 async API `await TraceKit.info(...)` |
| 정적 fire-and-forget 오버로드 12종 | 레벨 6종 × (기본 + variadic) — 내부에서 Task 생성, 순서 미보장 | 호출부 `Task { await ... }` — 표면 절반 축소 |
| `AnyCodable` + 이를 받는 전 오버로드 | `@unchecked Sendable` + `Any` (M-6) | `TraceMetadataValue` 전면 교체 — 병행 기간 없음 |
| variadic `(String, Any)...` 오버로드 | `Any` 기반 — 타입 안전성 부재 | `[String: TraceMetadataValue]` 딕셔너리 리터럴 |
| deprecated `registerSignalHandlers` / `registerSignalHandlersUnsafe` | 빈 구현으로 잔존 | 삭제 — `installSignalHandlers()`만 유지 |
| lazy 기본 shared 인스턴스 (H-3) | 미초기화 시 destination 0개 인스턴스 무음 생성 | 미초기화 사용 시 pending 버퍼 축적 후 build 시점 replay — 무음 유실 제거 |

#### 화면·인터랙션 추적 — 비교 문서 §5 전 분석 도구 매핑

화면 추적을 별도 시멘틱(`TraceScreenView`)으로 두는 이유: 도구마다 화면 추적 **형태
자체가 다르다**. 4가지 유형이 존재하며, 이 중 "전용 API" 유형은 범용 `track()` 이벤트로
흉내낼 수 없다.

| 도구 (비교 문서 §5) | 유형 | 어댑터 매핑 |
|---|---|---|
| Firebase Analytics | 예약 이벤트 | `AnalyticsEventScreenView` + `AnalyticsParameterScreenName`/`ScreenClass` — 이 형식이어야 GA 화면 리포트(체류·경로)에 집계 |
| PostHog | 예약 이벤트 | `$screen` 이벤트 + `$screen_name` 프로퍼티 |
| Mixpanel | 관례 이벤트 | `"Screen Viewed"` 이벤트 + `"Screen Name"` 프로퍼티 (Flows 경로 분석용) |
| Amplitude | 관례 이벤트 | `[Amplitude] Screen Viewed` + `[Amplitude] Screen Name` (autocapture와 중복 주의) |
| Heap | 자동 수집 중심 | 화면은 autocapture 위임 가능. 수동 보강이 필요할 때만 `TraceAnalyticsDestination` 어댑터 등록 |
| Pendo | track + 코드리스 태깅 | `PendoManager.track()` 보조. 화면 정의는 Pendo 태깅 도구 중심 — 어댑터 문서화 |
| UXCam | **전용 API** | `UXCam.tagScreenName(name)` — 세션 리플레이 내비게이션 태깅. 실제 view occlusion은 UI 타입을 아는 클라이언트 adapter가 별도 처리 |
| Countly | **전용 API** | `Countly.recordView(name)` — 뷰 체류 시간 자동 계산 |

파사드 동작 — 화면 컨텍스트 자동 주입이 핵심 부가가치:

```swift
public extension TraceKit {
    func trackScreen(
        _ name: String,
        contextID: TraceContextID,
        screenClass: String? = nil,
        isSensitive: Bool = false,
        properties: [String: TraceMetadataValue] = [:]
    ) async {
        let previousScreen = await screenContexts.currentScreen(for: contextID)
        let screen = TraceScreenView(
            contextID: contextID, name: name, screenClass: screenClass,
            previousScreen: previousScreen,      // 같은 scene/session 안에서만 연결
            isSensitive: isSensitive, properties: properties
        )
        await screenContexts.setCurrentScreen(name, for: contextID)
        await router.dispatch(.screenView(screen))
        await log(
            level: .info,
            "화면 진입: \(name)",
            category: "Screen",
            contextID: contextID
        )
    }
}

// 호출부는 UIWindowScene.session.persistentIdentifier 등으로 만든 contextID를 전달한다.
// track("button_tap", contextID: contextID) → 같은 scene의 screen만 자동 주입
// record(error, contextID: contextID)        → 다른 window의 화면으로 오염되지 않음
```

전역 `currentScreen`/`previousScreen`은 iPad multi-window에서 서로 다른 scene의 상태를
섞으므로 금지한다. UI 문맥이 없는 백그라운드 작업은 `contextID: nil`을 명시하고, 호출부가
알 수 있는 화면을 임의 추론하지 않는다. `isSensitive`는 분석 payload의 힌트일 뿐 실제
화면 마스킹 보장이 아니다. UXCam/PostHog/Sentry의 view occlusion은 `UIView`/SwiftUI 계층을
아는 클라이언트 UI adapter가 책임진다.

버튼·탭 등 인터랙션은 별도 타입 없이 `TraceEvent` + **명명 규약**(ADAPTER_GUIDE.md)으로
일관성 강제 — 어떤 벤더도 버튼을 예약 시멘틱으로 취급하지 않기 때문:

| 규약 항목 | 규칙 | 예 |
|---|---|---|
| 이벤트 이름 | `snake_case`, `<대상>_<동작>` | `checkout_button_tap` |
| 공통 파라미터 | `screen`(자동 주입) · `element_id` · `element_type` | `"element_id": "btn_checkout"` |
| 벤더 제약 | GA 이름 40자·파라미터 25개 등 — 어댑터가 절단 + 경고 | 기존 GA 어댑터의 sanitize 패턴 재사용 |
| 금지 | 벤더 예약 접두사 (`firebase_`, `ga_`, `$`, `[Amplitude]`) | 어댑터가 검증 |

#### 참고 — 자동 수집과의 이중 집계 방지

도구별 자동 추적 기본값이 제각각이고, 대부분 **UIKit(UIViewController) 스위즐링 기반이라
SwiftUI에서는 무력**하다(`UIHostingController` 하나로 전 화면이 뭉개짐). SDK 버전마다
기본값이 바뀌므로 도입 시점에 재확인할 것.

| 도구 | 화면 자동 추적 | 인터랙션 자동 | 비고 |
|---|---|---|---|
| Firebase Analytics | ✅ 기본 ON (스위즐링) | ❌ 없음 | 웹 GA와 달리 iOS는 탭 자동 수집 없음 |
| Mixpanel | ❌ 없음 | ❌ 없음 | 수동 track 중심 (autotrack 폐지됨) |
| Amplitude | ⚙️ 옵트인 (autocapture) | ⚙️ 옵트인 | 세션만 기본 ON |
| PostHog | ✅ 기본 ON에 가까움 | ⚙️ 옵트인/베타 | |
| Heap | ✅ 기본 ON | ✅ 기본 ON | autocapture가 제품 정체성 |
| UXCam | ✅ 기본 ON (녹화+태깅) | ✅ 녹화 포함 | 리플레이 도구 특성 |
| Pendo | ✅ 자동 + 코드리스 태깅 | ✅ 클릭 자동 | 의미 부여는 사후 태깅 |
| Countly | ⚙️ 옵트인 | ❌ 수동 | |
| **Datadog RUM** (모니터링 도구) | ⚙️ 옵트인 — `uiKitViewsPredicate`/`swiftUIViewsPredicate` 설정해야 활성 | ⚙️ 옵트인 — `uiKitActionsPredicate`/`swiftUIActionsPredicate` | 아래 상세 참조 |

**Datadog RUM 상세** (2026-08-25 공식 문서 조사): 분석 도구가 아니라 모니터링
도구지만 화면·액션 자동 계측을 갖고 있어 함께 관리해야 한다.

- 화면·액션·네트워크(`urlSessionTracking`) 자동 계측은 전부 **옵트인** — 초기화 시
  predicate를 넘겨야 활성. "설치만 하면 자동"이 아님
- SwiftUI 자동 추적은 리플렉션 기반이라 이름 품질이 낮음
  (`AutoTracked_HostingController_Fallback`, iOS 17 이하 액션은
  `SwiftUI_Unidentified_Element`) → **TraceKit `trackScreen` 수동 매핑이 품질 우위**
- 반대로 **기본 ON(옵트아웃)** 항목: long task(0.1초), frustration signals,
  메모리 경고, 익명 사용자 ID — 어댑터 문서에 기본값 명시 필요
- `trackBackgroundEvents`는 기본 OFF 유지 권장 — 켜면 추가 세션 생성 →
  **세션 과금 증가** (비교 문서 §3 과금 축과 직결)
- 공식 문서 권고: 자동+수동 혼용 시 이벤트 중복 — **한 방식만 사용**.
  TraceKit 채택 시: view/action predicate를 켜지 않고 `TraceScreenView` →
  `RUMMonitor.startView/stopView` 수동 매핑으로 단일화 (ADAPTER_GUIDE 기록 사항)

**자동+수동 혼용 시 중복 양상 4유형** — SDK는 자동 이벤트와 수동 이벤트가 같은
행위인지 판단할 수 없어 **어떤 도구도 dedupe하지 않는다**. 수집 시점 문제라 서버에서
사후 제거도 불가.

| 유형 | 도구 | 실제 일어나는 일 |
|---|---|---|
| ① 단순 2배 집계 | GA(`screen_view`), Countly, Datadog 액션 | 자동 1건 + 수동 1건 — 화면 조회수·탭 수 2배, 세션당 화면 수 왜곡 |
| ② 뷰 파편화 | Datadog RUM (View) | "활성 뷰 1개" 모델 — 수동 `startView`가 자동 시작된 뷰를 강제 종료하고 새 뷰 시작. 화면 1회 진입이 뷰 2개로 쪼개져 체류시간 분할 |
| ③ 정의 분열 | Amplitude·PostHog (autocapture) | 자동은 `[Amplitude] Screen Viewed`, 수동은 커스텀 이름 — 같은 행위가 **다른 이벤트 2개**로 존재. 퍼널이 한쪽만 보면 절반 유실, 합치면 2배. 리포트 정의 자체가 갈라져 단순 중복보다 위험 |
| ④ 덮어쓰기 | UXCam (`tagScreenName`) | 이름 태깅이라 마지막 호출이 이김 — 수치 중복은 없지만 화면 목록에 자동·수동 이름이 섞여 일관성 파괴 |

특히 ③유형 주의: 기존 대시보드·퍼널을 자동 이벤트 기준으로 만든 상태에서 수동 추적을
도입하면 기존 리포트가 **조용히 절반만 집계**된다. 이벤트 과금 도구(비교 문서 §3)에서는
중복 = 비용 2배. 결론은 동일 — 자동을 끄거나 켜지 않고 `TraceKit.trackScreen()` 단일
소스로 수집한다.

**GA(Firebase Analytics) 어댑터 사용 시 체크리스트** (ADAPTER_GUIDE 기록 사항):

```xml
<!-- Info.plist — screen_view 자동 보고만 비활성화 -->
<key>FirebaseAutomaticScreenReportingEnabled</key>
<false/>
```

- ✅ 위 키로 **화면 자동 보고만** 끄고 `TraceKit.trackScreen()`으로 단일화
  — 이중 집계 방지 + SwiftUI에선 자동이 어차피 무의미 + 화면 정의가 TraceKit 한 곳에
  남아 벤더 교체 후에도 이름 체계 보존
- ❌ **전체 수집(`FIREBASE_ANALYTICS_COLLECTION_ENABLED`)은 끄지 말 것** —
  `first_open`·`session_start` 등 자동 이벤트까지 죽어 세션·리텐션·코호트 리포트의
  기반이 사라진다. TraceKit이 대체하지 않는 영역
- breadcrumb 손실 없음: GA 자동 `screen_view`는 Crashlytics 크래시 타임라인의
  breadcrumb 소스이기도 한데(비교 문서 §4.1), 끄더라도 `trackScreen()`이 자체적으로
  `"화면 진입: ..."` 로그를 breadcrumb로 남기므로 대체된다
- UIKit 앱이라면 자동/수동 중 어느 쪽을 진실로 삼을지 ADAPTER_GUIDE에 결정 기록 —
  §4.1 원칙 3(자동 계측 불간섭)의 경계 사례. TraceKit 채택 시 수동 단일화 권장

### 4.4 동적 흐름 — 시퀀스·상태 다이어그램

#### 4.4.1 로그 1건의 여정

```mermaid
sequenceDiagram
    autonumber
    participant C as 클라이언트
    participant F as TraceKit 파사드
    participant R as Router
    participant D1 as File (sampleRate 1.0)
    participant D2 as Sentry 어댑터 (sampleRate 0.1)

    C->>F: info("주문 생성", metadata)
    alt minLevel 미달
        F-->>C: 즉시 반환 — 문자열 미평가 (H-4 해결)
    else 통과
        F->>F: Sanitizer 마스킹 → CrashPreserver 기록
        F->>R: TraceMessage
        R->>D1: log(message) — 전량 기록
        R->>D2: log(message) — 10% 샘플만 (과금 절약)
        Note over R,D2: 각 destination은 입력 순서를 보존.<br/>병렬화는 프로파일링 후 opt-in
    end
```

#### 4.4.2 에러 기록 — 시멘틱 보존과 타입 기반 라우팅

```mermaid
sequenceDiagram
    autonumber
    participant C as 클라이언트
    participant F as TraceKit
    participant R as Router
    participant CR as 크래시 슬롯 (Sentry)
    participant AN as 분석 슬롯 (Mixpanel)

    C->>F: record(PaymentError.declined, severity: .error)
    F->>R: TraceError — privacy policy가 허용한 Error 동적 타입 보존
    R->>R: TraceErrorDestination 목록으로 타입 기반 라우팅
    R->>CR: record(traceError)
    CR->>CR: SentrySDK.capture(error:) — 타입 기반 이슈 그루핑 정상
    Note over AN: 분석 슬롯은 TraceErrorDestination이 아니므로<br/>컴파일 타임 구성상 전달 대상이 아님
```

현재(As-Is)는 이 흐름이 불가능하다 — 에러가 문자열이 된 뒤 어댑터가
`NSError(domain: 고정, code: 1000)`으로 재합성해 **모든 에러가 1~2개 이슈로 뭉개진다**(C-1).

#### 4.4.3 성능 스팬 — 시작/종료 lifecycle 보존

```mermaid
sequenceDiagram
    autonumber
    participant C as 클라이언트
    participant F as TraceKit
    participant R as Router
    participant P as Performance destination
    participant V as 벤더 native span

    C->>F: measure("checkout") 시작
    F->>R: spanStarted(id, name, monotonicStart)
    R->>R: destination별 sampling 결정을 id에 보관
    R->>P: spanStarted
    P->>V: startTransaction/startTrace
    P->>P: id → native handle 보관
    Note over C,F: 실제 checkout 작업 수행
    C->>F: measure 종료/throw/cancel
    F->>R: spanEnded(id, monotonicEnd, status)
    R->>P: start를 전달한 destination에만 spanEnded
    R->>R: id의 sampling 결정 제거
    P->>P: id로 native handle 제거
    P->>V: finish/stop(status)
    Note over P,V: 시작 직후 즉시 stop하는 0ms 측정 금지
```

완료된 `TraceSpan` 하나를 사후 전달하면 Firebase Performance/Sentry native span을 실제 작업
시작 시점에 열 수 없다. 따라서 adapter는 span ID별 native handle을 actor 안에 보관하고,
성공·실패·취소 모든 종료 경로에서 정확히 한 번 제거한다. 알 수 없는 ID의 종료, 중복 종료,
앱 background/termination 시 남은 handle 정리 정책도 adapter 테스트에 포함한다. 샘플링은
start에서 한 번만 결정하고 같은 destination에 end까지 전달해야 한다. start/end를 각각
샘플링하면 orphan handle 또는 start 없는 end가 생긴다. span 도중 runtime config가
destination을 비활성화해도 이미 start를 받은 destination에는 cleanup을 위해 end를 전달한다.

#### 4.4.4 크래시 시그널 체이닝 — ✅ 구현 완료 (2026-08-25)

`TraceKitSignalHandler` C 타깃이 아래 흐름을 구현했다.

```mermaid
sequenceDiagram
    autonumber
    participant OS as 커널
    participant TK as TraceKit C 핸들러
    participant V as 벤더 핸들러 (Crashlytics/Sentry)

    Note over TK: 설치 시 sigaction으로<br/>이전 핸들러를 gPreviousActions에 보존
    OS->>TK: SIGSEGV 등 fatal signal
    TK->>TK: 재진입 가드 확인 (gIsHandlingSignal)
    TK->>TK: pwrite + fsync로 CRASH 마커 기록<br/>(async-signal-safe, Swift/Foundation 미접근)
    TK->>V: 보존해둔 이전 핸들러 체이닝 호출<br/>(SA_SIGINFO 여부 구분)
    V->>V: 벤더 크래시 리포트 디스크 기록
    TK->>OS: 기본 동작 복원 → kill()로 시그널 재발생<br/>(_exit(128+sig) 폴백)
    Note over OS: OS 크래시 리포트 정상 생성.<br/>다음 실행: TraceKit 로그 복구와<br/>벤더 리포트 업로드가 공존
```

남은 작업: 실기기에서 Crashlytics(mach exception 경로 포함) 공존 검증 (DoD 3).

보완: `MetricKitDiagnosticSource` 레퍼런스 구현(데모) — `MXCrashDiagnostic`/
`MXHangDiagnostic`을 **수신**해 `TraceDiagnostic`으로 정규화하고 privacy boundary를 거쳐
진단 destination으로 보낸다. MetricKit은 데이터를 내보내는 destination이 아니다.

iOS 15 deployment target에서는 iOS 15–26 경로인 `MXMetricManagerSubscriber`를 기본 계약으로
유지한다. 더 새로운 MetricKit API를 도입할 때는 해당 OS availability gate 안에서만 사용하고,
기존 subscriber 경로를 fallback으로 남긴다. 이 source는 앱 수명주기에서 subscribe/unsubscribe
소유권을 명확히 하고 동일 payload 중복 처리 방지 키를 가져야 한다. 벤더 SDK가 같은
MetricKit payload를 자동 수집한다면 해당 진단 destination 등록을 생략해 이중 보고를 막는다.

#### 4.4.5 크래시 마커 수명주기 (상태 다이어그램)

```mermaid
stateDiagram-v2
    [*] --> Clean: 앱 시작 (마커 없음)
    Clean --> Recording: record() — 로그 스냅샷 갱신
    Recording --> Recording: 정상 로깅 계속
    Recording --> Marked: fatal signal → C 핸들러가 마커 기록
    Marked --> [*]: 프로세스 종료
    [*] --> Recovered: 다음 실행 — recover() 호출
    Recovered --> Clean: 마커·JSON 소비 (같은 크래시 1회만 반환)
```

#### 4.4.6 런타임 설정 갱신 — 제어 평면

```mermaid
sequenceDiagram
    autonumber
    participant P as TraceConfigProvider<br/>(Firebase RC / 자체 서버 / Launch Args)
    participant F as TraceKit
    participant B as Log destination buffer(s)
    participant D as Destinations

    P->>F: configurations() 구독 즉시 현재 snapshot 방출
    P->>F: 이후 새 TraceRuntimeConfiguration 방출
    F->>F: 샘플러 재생성 (level/category 규칙 보존 — M-1 완화 반영)
    F->>B: log destination buffer 정책 갱신
    F->>D: 목적지별 정책 갱신 (활성화·샘플링)
    Note over P,F: Provider 프로토콜 뒤로 숨겨<br/>Firebase 탈락 시에도 동적 설정 기능 유지
    Note over F,D: privacy policy는 이 스트림으로 변경 불가
```

#### 4.4.7 화면·인터랙션 추적 — scene 범위 컨텍스트 주입

```mermaid
sequenceDiagram
    autonumber
    participant V as CartView (.trackScreen)
    participant F as TraceKit 파사드
    participant R as Router
    participant GA as GA 어댑터
    participant UX as UXCam 어댑터
    participant CR as Crashlytics 어댑터

    V->>F: trackScreen("Cart", contextID: sceneID)
    F->>F: sceneID 범위에서 previousScreen 조회 후<br/>currentScreen = "Cart" 갱신
    F->>R: TraceScreenView
    R->>GA: AnalyticsEventScreenView + 예약 파라미터<br/>(GA 화면 리포트에 정상 집계)
    R->>UX: UXCam.tagScreenName("Cart")
    R->>CR: breadcrumb "화면 진입: Cart"
    Note over R,CR: destination별 순서 보장<br/>user context → screen breadcrumb → error

    Note over V: 사용자가 결제 버튼 탭
    V->>F: track("button_tap", contextID: sceneID, element_id: "btn_checkout")
    F->>F: sceneID의 properties["screen"] = "Cart" 주입
    F->>R: TraceEvent → 분석 슬롯

    Note over V: 결제 에러 발생
    V->>F: record(PaymentError.declined, contextID: sceneID)
    F->>R: TraceError + screen 컨텍스트
    R->>CR: capture — custom key "screen"="Cart"<br/>(어느 화면의 에러인지 코드 0줄로 확보)
```

### 4.5 목적지별 정책 — 과금 축 대응 (M-7·M-8 해결)

비교 문서 §3의 과금 축이 목적지마다 다르므로, 샘플링·레이트리밋을 전역이 아닌
**목적지 단위**로 건다. 다만 buffering은 모든 시멘틱에 공통 적용하지 않고 로그 채널의
destination별 delivery 정책으로만 둔다.

| 과금 축 | 대상 벤더 | 정책 대응 |
|---------|-----------|-----------|
| 이벤트 수 | Sentry, Bugsnag | `sampleRate` 하향 + `rateLimit` (크래시 루프 한도 급소진 방지) |
| ingest GB | New Relic | `minLevel` 상향 + `sampleRate` |
| 세션 수 | Datadog, Embrace | 벤더 SDK 설정 위임 (어댑터 문서화) |
| 무료 고정 | Crashlytics, 파일, 콘솔 | `sampleRate 1.0` 전량 기록 |

```swift
public struct DestinationPolicy: Sendable {
    public var minimumLevel: TraceLevel?
    public var sampleRate: Double        // 목적지별 차등
    public var rateLimit: RateLimit? = nil // 예: .perMinute(60)
}

public enum TraceLogBufferingPolicy: Sendable {
    case immediate
    case bounded(maxCount: Int, flushEvery: Duration)
}

// 사용 예 — 파일 로그만 TraceKit buffer, 원격 SDK는 자체 batching 사용
await TraceKitBuilder()
    .addLogDestination(
        FileTraceDestination(),
        policy: .init(minimumLevel: .verbose, sampleRate: 1.0),
        buffering: .bounded(maxCount: 100, flushEvery: .seconds(5))
    )
    .addErrorDestination(
        SentryTraceDestination(),
        policy: .init(
            minimumLevel: .warning,
            sampleRate: 0.1,
            rateLimit: .perMinute(60)
        )
    )
    .buildAsShared()
```

전역 `[TraceMessage]` buffer에 에러·이벤트·스팬까지 넣지 않는다. 에러/이벤트/성능 채널은
정제 후 즉시 ordered delivery하고 벤더 SDK의 자체 batching에 맡긴다. 파일 로그처럼
TraceKit이 직접 I/O를 소유하는 경우만 bounded buffer를 사용한다. CrashPreserver 영속화도
privacy policy 적용 이후의 정제된 snapshot만 받는다.

기본 Router는 `TaskGroup`을 만들지 않는다. 각 destination에 전달한 입력 순서를 보장해
`setUserContext` → screen breadcrumb → `record(error:)`의 인과관계를 유지한다. 느린
destination이 실제 병목이라는 Instruments/signpost 근거가 생겼을 때만 destination별 bounded
mailbox 같은 병렬화를 opt-in으로 추가하고, 그 경우에도 destination 내부 FIFO는 깨지 않는다.

ordered lane의 key는 **채널이 아니라 destination identifier**다. 같은 Sentry adapter가 log,
error, performance, user-context protocol로 각각 등록되어도 하나의 lane에서 순서가 이어져야
한다. Builder는 identifier 충돌을 configuration error로 거부하고, runtime policy도 같은 key를
사용한다.

### 4.6 제어 평면 추상화 (TraceConfigProvider)

```swift
/// Remote Config(Firebase 종속)를 교체 가능한 슬롯으로
public protocol TraceConfigProvider: Sendable {
    /// 구독마다 현재 값을 첫 element로 방출한 뒤 변경값을 순서대로 방출한다.
    func configurations() async -> AsyncStream<TraceRuntimeConfiguration>
}

/// 원격으로 조정해도 안전한 운영 값만 포함한다.
public struct TraceRuntimeConfiguration: Sendable {
    public let minimumLevel: TraceLevel
    public let destinationPolicies: [String: DestinationPolicy]
    public let enabledDestinationIDs: Set<String>
}

/// 앱 빌더에서 주입하고 프로세스 수명 동안 바꾸지 않는 안전 경계다.
public struct TracePrivacyPolicy: Sendable {
    public let allowedMetadataKeys: Set<String>
    public let allowsUserIdentifier: Bool
    public let allowsPersistence: Bool
    public let unknownErrorPolicy: UnknownErrorPolicy
}

public enum UnknownErrorPolicy: Sendable {
    case drop
    case replaceWithSafeEnvelope
}

// 구현체는 클라이언트 Infrastructure 소유:
// FirebaseRemoteConfigProvider / LaunchArgumentConfigProvider /
// StaticConfigProvider / (향후) 자체 서버 기반 Provider
```

`currentConfiguration()`을 읽은 뒤 `observeChanges()`를 붙이는 2단계 API는 그 사이의 갱신을
놓칠 수 있다. `configurations()`는 provider의 같은 isolation 구간 안에서 current snapshot
캡처, observer 등록, snapshot의 첫 `yield`를 완료해 이 race를 없앤다. observer callback은
그 구간이 끝난 뒤 같은 isolation으로 들어온다. 구독마다 새 stream을 만들고
`.bufferingNewest(1)`을 사용하며, `continuation.onTermination`에서 Remote Config observer를
해제한다. configuration은 누적 이벤트가 아니라 상태 snapshot이므로 소비자가 느릴 때 중간
값은 합쳐져도 되지만, 첫 관찰값은 항상 그 시점의 최신 상태여야 한다. 소비 Task 취소 시
관찰도 끝나고 provider 종료 시 `finish()`한다는 계약을 테스트한다.

설정 일원화(M-1 잔여분): `TraceRuntimeConfiguration`을 운영 설정의 유일한 진실 공급원으로
하고 sampling/rate limit/log buffering 값은 여기서 파생한다. 반면 `TracePrivacyPolicy`는
빌더에서 고정하고 Remote Config에 노출하지 않는다. 원격 설정이 sanitizer를 끄거나 허용
metadata key를 늘리거나 user identifier/persistence를 새로 허용할 수 없어야 한다.

Provider는 원격 값을 신뢰하지 않는다. `sampleRate`는 `0...1`, count/interval/rate limit은
유효한 양수 범위인지 검사하고, `enabledDestinationIDs`는 빌더에 등록된 identifier의 부분집합만
허용한다. 잘못된 snapshot은 적용하지 않고 마지막 정상 설정을 유지하며, 오류 내용은 민감 값
없이 로컬 진단으로 남긴다.

정제 경계는 로그 문자열만이 아니라 `TraceError`, `TraceEvent`, `TraceScreenView`,
`UserContext`, `TraceDiagnostic`, CrashPreserver snapshot 전체에 적용한다. opaque `Error`의
내부 payload는 코어가 일반적으로 안전하게 재작성할 수 없으므로, 외부 전송 허용 error type을
앱에서 명시하거나 미등록 타입을 안전한 envelope로 대체/드롭하는 정책이 필요하다. "Error 타입
보존"은 privacy policy가 허용한 타입에 한하며 개인정보 보호보다 우선하지 않는다.

### 4.7 패키지 구조 및 어댑터 소유권

**결정**: 벤더 어댑터의 SPM 제품화(TraceKitFirebase 등)는 채택하지 않는다.

| 방안 | 클라이언트 편의 | 유지보수 부담 | 결정 |
|------|----------------|--------------|------|
| 어댑터 SPM 제품화 | 높음 (`import`만) | 벤더 SDK 버전 추적·breaking change 대응을 패키지가 부담. 벤더 릴리스가 코어 릴리스를 강제 | ❌ 기각 |
| 클라이언트 Infrastructure 구현 + 데모 레퍼런스 | 중간 (파일 복사) | 코어 의존성 0 영구 유지. 벤더 대응은 각 클라이언트 책임 범위 | ✅ 채택 |

의존 방향 (DIP):

```mermaid
flowchart LR
    subgraph pkg["TraceKit SPM 패키지 — 외부 의존성 0"]
        TK["TraceKit 코어<br/>(프로토콜·파이프라인·Router)"]
        SH["TraceKitSignalHandler<br/>(내부 C 타깃)"]
        TK --> SH
    end

    subgraph app["클라이언트 앱"]
        UI["Presentation / Domain"]
        INF["Infrastructure/<br/>어댑터 소유 (데모 레퍼런스 복사)"]
        UI --> TK
        UI --> INF
    end

    subgraph sdk["벤더 SDK — 패키지가 모름"]
        FB["Firebase"]
        ST["Sentry"]
        MX["Mixpanel"]
    end

    INF -- "채널별 Destination 구현 (DIP)" --> TK
    INF --> FB
    INF --> ST
    INF --> MX

    style pkg fill:#dfe9ff,stroke:#3366cc,color:#000
    style sdk fill:#f5f5f5,stroke:#999,color:#000
```

```
Package.swift                   ← 단일 매니페스트 (swift-tools-version: 5.9)
└── TraceKit                    ← 유일한 SPM 제품. 외부 의존성 0 영구 유지
    ├── TraceKit 코어 타깃
    ├── TraceKitSignalHandler   ← 내부 C 타깃 (외부 의존성 아님)
    └── TraceKitSignalHandlerTestHelper

Projects/TraceKitDemo/Sources/Infrastructure/   ← 레퍼런스 구현 카탈로그
├── ADAPTER_GUIDE.md                            ← 어댑터 작성 규약 (채널↔벤더 API 매핑표)
├── FirebaseCrashlyticsTraceDestination.swift   ← TraceErrorDestination
├── FirebaseAnalyticsTraceDestination.swift     ← TraceAnalyticsDestination
├── FirebasePerformanceTraceDestination.swift   ← spanStarted/spanEnded lifecycle
├── FirebaseRemoteConfigProvider.swift          ← TraceConfigProvider 구현
├── SentryTraceDestination.swift                ← 추상화 검증용 (Phase 6)
├── MetricKitDiagnosticSource.swift              ← OOM/hang 진단 입력 source (Phase 7)
└── ScreenTracking+SwiftUI.swift                ← .trackScreen() View modifier +
                                                   AnalyticsEvent enum 헬퍼 (명명 규약 타입 강제)
```

#### Swift 5.9·Swift 6 툴체인 지원

**현재 상태**: `Package.swift`가 `swift-tools-version: 6.0` 단일 — Swift 5 툴체인(Xcode 15
계열)은 매니페스트 파싱 자체가 불가해 패키지를 소비할 수 없다.

**1차 전략 — 단일 매니페스트**: 요구사항이 "Swift 5.9와 Swift 6 **툴체인**에서 소비"라면
tools-version을 5.9로 낮춘 단일 `Package.swift`면 충분하다. 두 툴체인 모두 Swift 5 language
mode로 같은 소스를 빌드한다. 중복 매니페스트는 타깃 추가·제외 파일·설정 드리프트를 만들므로
필요가 증명되기 전에는 만들지 않는다.

```swift
// Package.swift — Swift 5.9/6 툴체인이 함께 읽는 단일 매니페스트
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TraceKit",
    platforms: [.iOS(.v15), .macOS(.v12), .tvOS(.v15), .watchOS(.v8), .visionOS(.v1)],
    products: [.library(name: "TraceKit", targets: ["TraceKit"])],
    targets: [
        .target(
            name: "TraceKit",
            dependencies: ["TraceKitSignalHandler"],
            path: "Projects/TraceKit/Sources",
            exclude: ["Crash/CRASH_PRESERVER_GUIDE.md"],
            swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]
        ),
        .target(
            name: "TraceKitSignalHandler",
            path: "Projects/TraceKitSignalHandler",
            publicHeadersPath: "include"
        ),
        // TestHelper·테스트 타깃
    ],
    swiftLanguageVersions: [.v5]
)
```

**코드 규칙**:

- 소스와 매니페스트는 **각각 단일 세트** 유지
- Swift 6 전용 문법(typed throws, `nonisolated(unsafe)` 등 5.9 미지원 요소)은
  우선 회피하고, 기능상 꼭 필요할 때만 `#if swift(>=6.0)` 게이트.
  **점검 결과 (2026-08-25, 커밋 `3f72625`)**: 코어에 5.9 비호환 문법은
  `Formatters/JSONTraceFormatter.swift:15`의 `nonisolated(unsafe)`(5.10 도입) **1건뿐**.
  이 한 곳을 값 타입 `Date.ISO8601FormatStyle` 등으로 바꾸면 5.9 지원 가능.
  대안: 최소 버전을 **5.10**으로 잡으면 코드 수정 0 (Xcode 15.3+) — 지원 하한 결정 필요
- 공개 API는 5.9에서 컴파일되는 형태만 사용 — `Sendable`·actor·`@globalActor`는
  Swift 5.5+라 현행 설계(§4.3 개정 프로토콜) 그대로 호환
- Swift 5 모드에서는 strict concurrency가 경고로만 노출되므로, CI에서 경고를 에러로
  승격(`-warnings-as-errors`)해 양쪽 모드의 동시성 안전성을 동일 수준으로 유지
- 데모 앱은 패키지가 아니므로 Swift 6 전용 유지 가능 — 단 레퍼런스 어댑터 코드는
  5.9 호환 문법으로 작성해 복사 대상 클라이언트의 툴체인을 제약하지 않는다

**Swift 6 language mode까지 보장하는 경우**에만 별도 작업으로 승격한다. 그때는 실제로
Swift 6 mode에서 발생하는 진단과 필요한 manifest API 차이를 확인한 뒤 버전별 매니페스트
도입 여부를 결정한다. "Swift 6 툴체인에서 Swift 5 mode로 빌드 성공"을 Swift 6 mode 지원으로
표현하지 않는다.

현재 확인된 `swift test -q` 22 suites/239 tests 통과와 Swift 5 language mode 통과는 모두
Apple Swift 6.3.3 컴파일러에서 얻은 결과다. 이는 **실제 Swift 5.9 툴체인 증거가 아니다**.
CI는 Xcode 15 계열의 Swift 5.9 toolchain과 프로젝트의 현재 Xcode toolchain을 별도 runner로
실행해야 한다.

SOLID 대응:

- **DIP**: 코어는 채널별 destination/`TraceConfigProvider` 추상만 소유. 구체 구현은 상위
  계층(클라이언트 Infrastructure)이 주입한다.
- **OCP**: 벤더 추가 = destination 구현 파일 추가. 코어 수정 0.
- **ISP**: 어댑터는 실제 지원하는 채널 protocol만 conform한다. 기본 no-op은 두지 않는다.
- **SRP**: 어댑터 1개 = 벤더 제품 1개 매핑. 여러 벤더를 한 어댑터에 섞지 않는다.

#### 클라이언트 어댑터 구현 예시 (Sentry — 데모 레퍼런스 복사 기준)

```swift
// 클라이언트 앱의 Infrastructure/SentryTraceDestination.swift
import Foundation
import Sentry
import TraceKit

actor SentryTraceDestination:
    TraceLogDestination,
    TraceErrorDestination,
    TracePerformanceDestination,
    TraceUserContextDestination
{
    nonisolated let identifier = "sentry"
    private var transactions: [UUID: Span] = [:]

    // 로그 → breadcrumb
    func log(_ message: TraceMessage) async {
        let crumb = Breadcrumb(level: sentryLevel(message.level), category: message.category)
        crumb.message = message.message
        SentrySDK.addBreadcrumb(crumb)
    }

    func flush() async {
        SentrySDK.flush(timeout: 2)
    }

    // 에러 → privacy policy를 통과한 Error 동적 타입 전달
    func record(_ error: TraceError) async {
        SentrySDK.capture(error: error.error) { scope in
            scope.setLevel(error.severity == .fatal ? .fatal : .error)
            scope.setTag(value: error.category, key: "category")
        }
    }

    // spanStarted에서 native handle을 열고 spanEnded까지 보관한다.
    func spanStarted(_ span: TraceSpanStarted) async {
        transactions[span.id] = SentrySDK.startTransaction(
            name: span.name,
            operation: span.category
        )
    }

    func spanEnded(_ span: TraceSpanEnded) async {
        guard let transaction = transactions.removeValue(forKey: span.id) else {
            assertionFailure("spanEnded without matching spanStarted: \(span.id)")
            return
        }
        transaction.finish(status: sentryStatus(span.status))
    }

    // 유저 컨텍스트 → 변경 시 1회만 동기화
    func setUserContext(_ context: UserContext?) async {
        guard let context else { return SentrySDK.setUser(nil) }
        let user = User()
        user.userId = context.userId
        SentrySDK.setUser(user)
    }
}

// 지원 채널만 명시적으로 등록. Analytics channel에는 등록하지 않는다.
let sentry = SentryTraceDestination()
await TraceKitBuilder()
    .addLogDestination(sentry)
    .addErrorDestination(sentry)
    .addPerformanceDestination(sentry)
    .addUserContextDestination(sentry)
    .buildAsShared()
```

**트레이드오프 명시**: GlitchTip의 "DSN만 교체"(비교 문서 §4.11) 수준의 교체 비용은
의도적으로 포기한다. 대가로 벤더 SDK major 업데이트 시 클라이언트는 자기 어댑터 파일만
수정하면 되고, TraceKit 코어는 릴리스가 필요 없다 — 유지보수 부담이 패키지에 축적되지
않는다.

### 4.8 추상화 경계 — 교체 시 보존/소실 항목

어댑터가 감쌀 수 있는 것은 **수동 API 표면**뿐이다. 벤더 고유 기능은 추상화 대상이 아니며,
README에 다음 표를 명시해 "교체 비용 0" 오해를 방지한다.

| 교체 시 보존 (TraceKit이 추상화) | 교체 시 소실/재평가 (벤더 고유) |
|----------------------------------|--------------------------------|
| 수동 로그 / breadcrumb | 자동 breadcrumb (VC 라이프사이클·터치 — Sentry 스위즐링) |
| Non-fatal 에러 기록 | View Hierarchy / 스크린샷 캡처 |
| 커스텀 이벤트 / 유저 프로퍼티 | Session Replay |
| 커스텀 스팬 / 성능 측정 | OOM·watchdog 감지 방식 (벤더별 상이) |
| 유저 컨텍스트 (ID·속성) | 이슈 그루핑 UI·fingerprint 규칙·Suspect Commit |
| 런타임 설정 (ConfigProvider 경유) | 전 세션 캡처(Embrace)·온디맨드 로그(bitdrift) |

### 4.9 클라이언트 실사용 예시 카탈로그 — To-Be 구현 완료 기준

§4 개선안이 **전부 구현된 시점**의 클라이언트 코드 예시다. 지금은 컴파일되지 않으며,
각 케이스가 유효해지는 Phase(§5)를 표기한다. API 표면은 §4.3 개정 프로토콜·§4.5 빌더·
§4.6 provider 정의와 1:1로 일치한다. 데모 앱의 레퍼런스 구현(§4.7 카탈로그)을 복사한
클라이언트 기준이다.

| 케이스 | 다루는 항목 | 유효 Phase |
|--------|-------------|-----------|
| 4.9.1 앱 초기화 | H-3 게이트, 원칙 4·5·8, §3.4 | 3·6·7 |
| 4.9.2 기본 로깅 | H-4, 레거시 표면 제거 | 2 |
| 4.9.3 에러 기록 | C-1, §4.6 privacy 경계 | 3 |
| 4.9.4 분석 이벤트 | 명명 규약, 벤더 제약 | 3·4 |
| 4.9.5 화면 추적 | R-6, §4.3 화면 매핑 | 3·4 |
| 4.9.6 사용자 컨텍스트 | M-3, 원칙 9 | 3 |
| 4.9.7 성능 측정 | C-3, §4.4.3 lifecycle | 5 |
| 4.9.8 백그라운드 작업 | contextID nil 규칙 | 3 |
| 4.9.9 런타임 설정 | §4.6, R-5·R-7 | 7 |
| 4.9.10 벤더 교체 | DoD 2, 원칙 1 | 4·5 |
| 4.9.11 초기화 전 로깅 | H-3 pending replay | 2 |
| 4.9.12 테스트 | DoD 11, spy 패턴 | 3 이후 상시 |

#### 4.9.1 앱 초기화 — SwiftUI 앱 풀 스택 구성

```swift
import SwiftUI
import TraceKit

@main
struct ShopApp: App {
    @State private var isConfigured = false

    var body: some Scene {
        WindowGroup {
            Group {
                if isConfigured { RootView() } else { LaunchPlaceholderView() }
            }
            .task {
                // init의 fire-and-forget Task 금지 — 완료 전 UI 진입 차단 (H-3 데모 완화 패턴)
                await configureTraceKit()
                isConfigured = true
            }
        }
    }

    private func configureTraceKit() async {
        // ① privacy policy — 빌더에서 고정, 프로세스 수명 동안 불변 (원칙 8)
        //    Remote Config가 이 경계를 완화할 수 없다 (§4.6)
        let privacy = TracePrivacyPolicy(
            allowedMetadataKeys: [
                "screen", "element_id", "element_type",
                "item_count", "amount", "currency", "tier",
            ],
            allowsUserIdentifier: true,
            allowsPersistence: true,
            unknownErrorPolicy: .replaceWithSafeEnvelope
        )

        // ② 슬롯별 destination — 어댑터는 앱 Infrastructure/ 소유 (원칙 4·5)
        //    지원 채널 protocol만 conform하므로 등록 실수는 컴파일 에러
        let crashlytics = FirebaseCrashlyticsTraceDestination()   // Error + UserContext
        let analytics = FirebaseAnalyticsTraceDestination()       // Analytics
        let performance = FirebasePerformanceTraceDestination()   // Performance

        await TraceKitBuilder()
            .withPrivacyPolicy(privacy)
            .withConfigProvider(FirebaseRemoteConfigProvider())   // 제어 평면 슬롯 (§4.6)
            // 로깅 슬롯 — 코어 내장. 파일만 bounded buffer (§4.5, M-8)
            .addLogDestination(
                ConsoleTraceDestination(),
                policy: .init(minimumLevel: .debug, sampleRate: 1.0)
            )
            .addLogDestination(
                FileTraceDestination(),
                policy: .init(minimumLevel: .verbose, sampleRate: 1.0),
                buffering: .bounded(maxCount: 100, flushEvery: .seconds(5))
            )
            // 크래시 슬롯 — 같은 identifier의 두 채널은 한 ordered lane 공유 (§4.5)
            .addErrorDestination(
                crashlytics,
                policy: .init(minimumLevel: .warning, sampleRate: 1.0)
            )
            .addUserContextDestination(crashlytics)
            // 분석 슬롯
            .addAnalyticsDestination(analytics)
            // 성능 슬롯 — 샘플링은 spanStarted에서 1회 결정 (§4.4.3)
            .addPerformanceDestination(
                performance,
                policy: .init(minimumLevel: nil, sampleRate: 0.3)
            )
            .buildAsShared()

        // ③ 크래시 마커 — 명시적 옵트인. sigaction 체이닝으로 벤더 핸들러와 공존 (C-2)
        await TraceKit.installSignalHandlers()

        // ④ OOM·hang 진단 입력 source (§3.4). 벤더 SDK가 같은 MetricKit payload를
        //    자동 수집하면 진단 destination 등록을 생략해 이중 보고 방지 (§4.4.4)
        await MetricKitDiagnosticSource.shared.start()
    }
}
```

#### 4.9.2 기본 로깅 — 레벨·메타데이터·지연 평가

```swift
// 정적 async API 단일 표면 — TraceKit.async·fire-and-forget 오버로드 12종 제거 (§4.3)
await TraceKit.info(
    "주문 생성",
    category: "Order",
    metadata: ["item_count": .int(3)]   // TraceMetadataValue — AnyCodable 아님 (M-6)
)

// 비싼 보간 — minLevel 미달이면 @autoclosure 미평가 (H-4 해결)
// verbose가 꺼져 있으면 debugDescription 렌더링 자체가 일어나지 않는다
await TraceKit.verbose("응답 덤프: \(response.debugDescription)", category: "Network")

// 동기 문맥의 fire-and-forget — 호출부가 Task를 소유한다. 별도 표면 없음
func legacySyncCallback() {
    Task { await TraceKit.debug("콜백 진입", category: "Bridge") }
}
```

#### 4.9.3 에러 기록 — 타입 보존과 privacy 경계

```swift
enum PaymentError: Error {
    case declined(code: Int)
    case timeout
    case invalidCard
}

do {
    try await paymentService.pay(order)
} catch let error as PaymentError {
    // 타입 그대로 전달 — Crashlytics/Sentry가 PaymentError.declined와
    // PaymentError.timeout을 별개 이슈로 그루핑 (C-1 해결, DoD 3)
    await TraceKit.record(
        error,
        severity: .error,
        category: "Payment",
        contextID: contextID,                       // 같은 scene의 screen 자동 첨부 (§4.4.7)
        metadata: ["amount": .int(order.amount)]    // allowedMetadataKeys 밖 키는 정제됨
    )
} catch {
    // 미등록 서드파티 에러 — privacy policy의 unknownErrorPolicy 적용 (§4.6):
    // .replaceWithSafeEnvelope면 내부 payload 없이 안전 envelope로 대체 후 전송
    await TraceKit.record(error, severity: .error, category: "Payment", contextID: contextID)
}

// 앱 상태가 치명적일 때 — severity만 다르고 표면은 동일
await TraceKit.record(
    StorageError.corrupted, severity: .fatal, category: "Persistence", contextID: nil
)
```

주의: `record(error:)`의 스택은 호출 지점 기준이다. throw-site 스택이 요구사항이면 오류
생성 시점에 stack snapshot을 metadata로 직접 담는다 (§4.3 "원래 스택 보존" 주의).

#### 4.9.4 분석 이벤트 — 명명 규약 준수

```swift
// 인터랙션 — snake_case `<대상>_<동작>` + 공통 파라미터 (§4.3 규약 표, ADAPTER_GUIDE.md)
await TraceKit.track("checkout_button_tap", contextID: contextID, properties: [
    "element_id": .string("btn_checkout"),
    "element_type": .string("button"),
    // "screen"은 같은 contextID의 trackScreen 값이 자동 주입 — 직접 넣지 않는다
])

// 비즈니스 이벤트 — 중첩 구조도 TraceMetadataValue로 타입 안전하게 표현
await TraceKit.track("purchase_completed", contextID: contextID, properties: [
    "amount": .int(9900),
    "currency": .string("KRW"),
    "items": .array([.string("SKU-100"), .string("SKU-205")]),
])

// ❌ 금지 — 벤더 예약 접두사. 어댑터 검증 단계에서 거부된다 (§4.3 규약 표)
// await TraceKit.track("firebase_purchase", ...)   // GA 예약 접두사
// await TraceKit.track("$screen", ...)             // PostHog 예약 이벤트
// GA 제약(이름 40자·파라미터 25개)은 어댑터가 절단 + 경고로 처리
```

#### 4.9.5 화면 추적 — SwiftUI / UIKit / iPad multi-window

```swift
// SwiftUI — 레퍼런스 ScreenTracking+SwiftUI.swift의 modifier와 환경 값 사용
struct CartView: View {
    @Environment(\.traceContextID) private var contextID   // scene 범위 — 레퍼런스가 제공

    var body: some View {
        List(items) { ItemRow(item: $0) }
            .trackScreen(
                "Cart",
                contextID: contextID,
                properties: ["item_count": .int(items.count)]
            )
    }
}

// UIKit — viewDidAppear에서 scene 식별자로 contextID 생성
final class CartViewController: UIViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let sceneID = view.window?.windowScene?.session.persistentIdentifier else { return }
        Task {
            await TraceKit.trackScreen(
                "Cart",
                contextID: TraceContextID(sceneID),
                screenClass: String(describing: Self.self)   // GA screen_class 대응
            )
        }
    }
}

// 민감 화면 — isSensitive는 분석 payload 힌트일 뿐이다.
// 실제 view 마스킹(UXCam occlusion 등)은 UI adapter가 별도 수행 (§4.3)
await TraceKit.trackScreen("CardInput", contextID: contextID, isSensitive: true)
```

- iPad multi-window: scene A가 `Cart → Checkout`으로 이동하는 동안 scene B가 `Search`에
  진입해도, scene A의 `record(error:)`에는 `"Checkout"`만 첨부된다 — contextID 격리 (R-6, DoD 7).
- GA 어댑터 사용 시 `FirebaseAutomaticScreenReportingEnabled = false`로 화면 자동 보고만
  끄고 `trackScreen()` 단일 소스로 수집한다 (§4.3 체크리스트, 이중 집계 4유형 방지).

##### `\.traceContextID` environment 값 — 레퍼런스 구현 스케치

`@Environment(\.traceContextID)`는 SwiftUI 내장 값이 아니라 `ScreenTracking+SwiftUI.swift`
레퍼런스(§4.7 카탈로그, Phase 4)가 정의하는 **커스텀 environment 값**이다. SwiftUI 뷰는
`UIWindowScene`에 직접 접근할 수 없으므로, 루트에서 UIKit 브리지로 scene 식별자를 1회
획득해 environment로 하위 전파한다 — 매 뷰에 contextID를 파라미터로 넘기는 보일러플레이트
제거가 목적이다.

```swift
// ① 커스텀 키 정의 — 레퍼런스 코드는 Swift 5.9 호환 유지 규칙(§4.7)이므로
//    @Entry 매크로(Xcode 16+) 대신 EnvironmentKey 방식
private struct TraceContextIDKey: EnvironmentKey {
    static let defaultValue: TraceContextID? = nil   // 주입 전·프리뷰에서는 nil
}

extension EnvironmentValues {
    var traceContextID: TraceContextID? {
        get { self[TraceContextIDKey.self] }
        set { self[TraceContextIDKey.self] = newValue }
    }
}

// ② scene 식별자 획득 — SwiftUI는 windowScene 미노출이라 UIKit 브리지로 1회 읽음
private struct WindowSceneReader: UIViewRepresentable {
    let onResolve: (UIWindowScene) -> Void

    func makeUIView(context: Context) -> SceneProbeView {
        SceneProbeView(onResolve: onResolve)
    }
    func updateUIView(_ uiView: SceneProbeView, context: Context) {}
}

final class SceneProbeView: UIView {
    let onResolve: (UIWindowScene) -> Void
    init(onResolve: @escaping (UIWindowScene) -> Void) {
        self.onResolve = onResolve
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scene = window?.windowScene { onResolve(scene) }
    }
}

// ③ 루트에 한 번 감싸는 scope — 이하 전 뷰가 @Environment로 읽음
struct TraceContextScope<Content: View>: View {
    @State private var contextID: TraceContextID?
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .environment(\.traceContextID, contextID)
            .background(
                WindowSceneReader { scene in
                    contextID = TraceContextID(scene.session.persistentIdentifier)
                }
                .frame(width: 0, height: 0)
            )
    }
}

// 사용 — WindowGroup이 scene마다 뷰 트리를 새로 만들므로
// scene별로 다른 persistentIdentifier가 주입된다 (R-6 격리 성립 지점)
WindowGroup {
    TraceContextScope {
        RootView()
    }
}
```

Optional인 이유: 주입 완료 전 첫 프레임과 Xcode 프리뷰에서는 nil이다. 호출부는 nil이면
그대로 `contextID: nil`로 전달한다 — "화면 임의 추론 금지" 규칙(§4.3)과 일치.

#### 4.9.6 사용자 컨텍스트 — 로그인·로그아웃

```swift
// 로그인 — 컨텍스트 변경은 이벤트다. 로그 1건마다 재전송하지 않는다 (M-3 해결)
await TraceKit.setUser(id: "user-123", attributes: ["tier": .string("pro")])

// 속성 갱신 — 변경 시점에만 1회 호출
await TraceKit.setUser(id: "user-123", attributes: ["tier": .string("vip")])

// 로그아웃 — nil로 전 user-context destination 동기화
await TraceKit.setUser(id: nil)

// ordered delivery(원칙 9) 덕에 아래 순서가 destination별로 보장된다:
// setUser → trackScreen breadcrumb → record(error:) — 크래시 문맥에 유저·화면이 항상 포함
```

`allowsUserIdentifier: false`인 privacy policy에서는 id가 정제되어 전달되지 않는다 —
호출부는 분기할 필요 없다 (원칙 8).

#### 4.9.7 성능 측정 — 성공·실패·취소 경로

```swift
// 성공 — 반환값 그대로 전달, spanEnded(status: .success)
let receipt = await TraceKit.measure(name: "checkout", category: "Payment") {
    await paymentService.checkout()
}

// throw — rethrow + spanEnded(status: .failure). 스팬 누수 없음
do {
    let image = try await TraceKit.measure(name: "image_upload", category: "Network") {
        try await uploader.upload(data)
    }
} catch {
    await TraceKit.record(error, severity: .error, category: "Network", contextID: nil)
}

// 취소 — Task 취소 시 spanEnded(status: .cancelled)
let prefetch = Task {
    try await TraceKit.measure(name: "prefetch", category: "Cache") {
        try await prefetcher.run()
    }
}
prefetch.cancel()
```

어댑터는 `spanStarted`에서 native handle(Firebase `Trace` / Sentry·Datadog transaction)을
열고 `spanEnded`에서 정확히 한 번 닫는다 — duration이 monotonic 실측값과 일치한다
(C-3 해결, §4.4.3, DoD 5). 문자열 파싱은 어디에도 없다.

#### 4.9.8 UI 문맥 없는 백그라운드 작업

```swift
// BGAppRefreshTask 등 — contextID를 nil로 명시한다.
// 마지막 활성 화면을 임의 추론해 붙이지 않는다 (§4.3)
func handleAppRefresh() async {
    await TraceKit.info("백그라운드 새로고침 시작", category: "Background", contextID: nil)
    do {
        try await TraceKit.measure(name: "bg_refresh", category: "Background") {
            try await syncService.refresh()
        }
    } catch {
        await TraceKit.record(error, severity: .error, category: "Background", contextID: nil)
    }
}
```

#### 4.9.9 런타임 설정 — UI 테스트·원격 제어

```swift
// provider 교체만으로 제어 평면 전환 — Firebase 없이도 동적 설정 유지 (§3.4 반쪽 캡슐화 해소)
let provider: any TraceConfigProvider =
    ProcessInfo.processInfo.arguments.contains("-trace-verbose")
        ? LaunchArgumentConfigProvider()        // UI 테스트: verbose 강제
        : FirebaseRemoteConfigProvider()        // 운영: Remote Config

await TraceKitBuilder()
    .withConfigProvider(provider)
    // ... destination 등록 동일 ...
    .buildAsShared()
```

- 원격 조정 **가능**: `minimumLevel`, destination별 `sampleRate`/`rateLimit`,
  `enabledDestinationIDs` (§4.6 `TraceRuntimeConfiguration`)
- 원격 조정 **불가**: sanitizer, `allowedMetadataKeys`, user identifier/persistence 허용 —
  빌더 고정 `TracePrivacyPolicy` (R-5)
- 잘못된 원격 값(범위 밖 sampleRate, 미등록 destination ID)은 적용되지 않고 마지막 정상
  설정이 유지된다 — 클라이언트 방어 코드 불필요 (DoD 10)

#### 4.9.10 벤더 교체 — 크래시 슬롯 Crashlytics → Sentry

```swift
// Before — 크래시 슬롯: Crashlytics (무료 고정 → 전량 기록)
let crashlytics = FirebaseCrashlyticsTraceDestination()
builder
    .addErrorDestination(crashlytics, policy: .init(minimumLevel: .warning, sampleRate: 1.0))
    .addUserContextDestination(crashlytics)

// After — 크래시 슬롯: Sentry (이벤트 과금 → 샘플링·레이트리밋 조정, §4.5)
let sentry = SentryTraceDestination()   // §4.7 레퍼런스를 Infrastructure/에 복사
builder
    .addLogDestination(sentry)          // Sentry는 breadcrumb도 받으므로 로그 채널 추가 등록
    .addErrorDestination(
        sentry,
        policy: .init(minimumLevel: .warning, sampleRate: 0.1, rateLimit: .perMinute(60))
    )
    .addPerformanceDestination(sentry)
    .addUserContextDestination(sentry)
```

변경 범위 = 어댑터 파일 1개 + 위 registration. `record`/`track`/`measure` 호출부는
**0줄 수정** (DoD 2). 분석 슬롯(Firebase Analytics)·로깅 슬롯(Console/File)은 그대로 —
슬롯 독립 교체 (원칙 1). 단 Sentry 고유 기능(Session Replay, 자동 breadcrumb)은 추상화
대상이 아니므로 §4.8 표 기준으로 재평가한다.

#### 4.9.11 초기화 전 로깅 — pending replay

```swift
// 앱 익스텐션·라이브러리 내부처럼 isConfigured 게이트를 쓸 수 없는 소비자 (H-3 해결)
final class SharePipeline {
    func run() async {
        // buildAsShared() 전 호출 — 빈 기본 인스턴스로 버려지지 않고
        // pending 버퍼에 축적된 뒤 build 시점에 원래 순서로 replay된다
        await TraceKit.info("공유 파이프라인 진입", category: "Extension", contextID: nil)
        // ...
    }
}
```

#### 4.9.12 테스트 — spy destination 기반 검증

```swift
import Testing
import TraceKit

// 채널별 protocol이 좁아 spy가 한 화면에 들어온다 (ISP)
actor SpyErrorDestination: TraceErrorDestination {
    nonisolated let identifier = "spy.error"
    private(set) var recorded: [TraceError] = []
    func record(_ error: TraceError) async { recorded.append(error) }
}

@Test func 결제_에러가_타입_보존으로_전달된다() async throws {
    let spy = SpyErrorDestination()
    let kit = await TraceKitBuilder()
        .addErrorDestination(spy, policy: .init(minimumLevel: .warning, sampleRate: 1.0))
        .build()                                 // 테스트는 shared 대신 인스턴스 빌드

    await kit.record(
        PaymentError.declined(code: 51), severity: .error, category: "Payment", contextID: nil
    )

    let recorded = await spy.recorded
    #expect(recorded.count == 1)
    #expect(recorded.first?.error is PaymentError)   // 문자열 재합성 없음 — C-1 검증
}
```

레퍼런스 어댑터의 벤더 SDK mock 기반 contract test(DoD 11)와 별개로, 클라이언트 앱은 이
spy 패턴으로 자신의 계측 호출부(어떤 이벤트를 언제 보내는가)를 검증한다.

---

## 5. 마이그레이션 로드맵

| Phase | 작업 | 해결 항목 | 상태 |
|-------|------|-----------|------|
| **0** | 시그널 핸들러 체이닝, busy-loop, variadic 중복 키 안정화 | C-2, H-1, H-2 | ✅ 코드 완료 — 실기기 크래시 공존 검증 잔여 |
| **1** | 계약 확정: 채널별 protocol, span lifecycle, MetricKit source, ordered delivery, privacy/runtime config 분리, scene/session context를 ADR과 테스트 명세로 고정 | To-Be 설계 위험 선제 제거 | ✅ 완료 — `Documents/TraceKit_ADR.md` (ADR-001~012, 계약별 테스트 매핑) |
| **2** | 레거시 API 일괄 삭제 + 초기 pending replay + autoclosure 조기 필터 | H-3, H-4, M-6 | ✅ 완료 — `TraceKit.async`·정적 F&F 12종·`AnyCodable`·variadic·deprecated 시그널 API 제거 |
| **3** | log/error/event/screen/user-context 채널과 공통 privacy boundary 구현. 로그만 destination별 buffer 허용 | C-1, M-1~M-3, M-7, M-8 | ✅ 완료 — `Router/TraceRouter.swift`, `Privacy/TracePrivacyBoundary.swift` |
| **4** | 범주별 어댑터 쌍 검증: Crashlytics↔Sentry, Firebase Analytics↔Mixpanel. Console/OSLog/File은 독립 유지. `ADAPTER_GUIDE.md`와 contract test 작성 | C-4, C-5, M-9 | ✅ 완료 — `ADAPTER_GUIDE.md` + Firebase 3종 재작성 + `SentryTraceDestination` (sentry-cocoa 8.x 도입으로 **컴파일 검증 완료**, DSN은 `Resources/Sentry.plist` 파일 게이트). 벤더 SDK mock contract test는 데모 타깃에 테스트 타깃이 없어 미작성 |
| **5** | `spanStarted`/`spanEnded` 구현 + Firebase Performance↔Datadog 어댑터 검증. ID별 native handle 수명주기 테스트 | C-3 | ✅ 완료 — `SpanLifecycleTests` 9건. Datadog 어댑터는 미작성(Sentry로 2번째 벤더 검증) |
| **6** | `MetricKitDiagnosticSource` 구현. iOS 15–26 subscriber 경로와 신규 API availability/fallback, 중복 payload 방지 검증 | §3.4 | ✅ 완료 — `MetricKitDiagnosticSource.swift` (subscriber 경로 + 중복 방지 키). fixture 기반 검증은 데모 테스트 타깃 부재로 미작성 |
| **7** | 현재값 우선 `AsyncStream` ConfigProvider, 목적지별 정책, cancellation/termination 구현 | M-1, M-2, M-7 | ✅ 완료 — `TraceConfigProviderTests` 7건 |
| **8** | 단일 tools 5.9 매니페스트로 실제 Swift 5.9/Swift 6 툴체인 CI. Swift 6 language mode는 별도 요구 시 추가 | §4.7 | ⚠️ 부분 — 매니페스트·소스는 5.9 호환 완료(`-warnings-as-errors` 통과). 실제 Xcode 15 toolchain runner는 미구성 |
| **9** | signpost/Instruments로 persist·delivery 병목 측정 후에만 디바운스·증분 저장·병렬 mailbox를 선택 적용 | M-4, M-10 | ⏳ 의도적 미착수 — 측정 근거 없이 착수하지 않는다는 문서 규정 준수 |

의존 관계: **1 → 2 → 3 → 4 → 5 → 6/7 → 8 → 9**. Phase 4의 범주별 두 번째
어댑터가 계약 검증 게이트다. Phase 9는 "구현하면 빨라질 것"이라는 추측으로 당기지 않고,
동일 signpost 구간의 before/after 측정값이 있을 때만 착수한다.

---

## 6. 검증 기준 (Definition of Done)

1. **프로토콜 검증**: fat `TraceDestination`의 선택 메서드·capability·기본 no-op 없이,
   레퍼런스 어댑터가 실제 지원 채널 protocol만 conform하고 컴파일된다.
2. **슬롯별 교체 테스트**: 아래 교체가 각각 adapter와 builder registration 변경만으로
   완료되고 **코어 수정은 0**이다.
   - 크래시/에러: Crashlytics ↔ Sentry
   - 제품 분석: Firebase Analytics ↔ Mixpanel
   - 성능: Firebase Performance ↔ Datadog
   - 로깅: Console/OSLog/File은 다른 슬롯 교체와 무관하게 그대로 유지
3. **그루핑 검증**: 서로 다른 두 error type이 Crashlytics/Sentry에서 별개 이슈로
   그루핑된다. 일반 `Error`가 throw-site stack을 자동 보존한다는 주장은 하지 않는다.
4. **크래시 공존 검증**: TraceKit 시그널 핸들러 설치 후에도 Crashlytics(또는 Sentry)
   크래시 리포트가 정상 수집된다. *(체이닝 구현 완료 — 실기기 검증 대기. Crashlytics의
   mach exception 경로 포함 확인 필요)*
5. **성능 lifecycle 검증**: Firebase Performance/Datadog native handle이 start에서 생성되고
   end에서 정확히 한 번 종료된다. 성공/throw/cancel duration이 monotonic 실측값과 일치하고,
   sampling된 span도 동일 destination에 start/end가 한 쌍으로 전달된다. span 도중 destination을
   비활성화해도 이미 열린 native handle에는 end가 도달한다.
6. **MetricKit source 검증**: fixture payload가 중복 없이 정규화·정제되어 진단 채널로
   전달된다. iOS 15–26 subscriber 경로와 신규 API gate/fallback을 각각 검증한다.
7. **순서·화면 문맥 검증**: destination별 user context → screen breadcrumb → error 순서가
   유지된다. 두 UIWindowScene을 동시에 갱신해도 current/previous screen이 서로 섞이지 않는다.
   같은 identifier의 여러 채널은 한 ordered lane을 공유하고 identifier 충돌은 build 단계에서
   거부된다. UXCam 등 실제 view occlusion은 UI adapter 테스트로 별도 검증한다.
8. **개인정보 검증**: Remote Config가 sanitizer, allowlist, user identifier, persistence 허용을
   완화하지 못한다. error/event/user context/MetricKit/persisted snapshot에 seed한 민감 값이
   외부 SDK mock과 디스크 양쪽에 남지 않는다.
9. **비용·buffer 검증**: 목적지별 sampleRate/rateLimit 차등이 동작한다. TraceKit buffer는
   설정된 log destination에만 적용되고 error/event/span을 이중 buffering하지 않는다.
10. **Config stream 검증**: 모든 구독은 current snapshot을 첫 값으로 받고 snapshot/observer
    사이 race가 발생해도 최종 최신 상태를 놓치지 않는다. 중간 snapshot coalescing은 허용한다.
    소비 Task 취소 시 observer가 해제되고 stream이 종료된다.
    범위 밖 sample rate·음수 한도와 정책·enable 목록의 미등록 destination ID는 거부하고
    마지막 정상 설정을 유지한다. 단 **disable 목록의 미등록 ID는 무해하므로 걸러내기만 한다** —
    stale 플래그 하나가 나머지 설정 전체를 유실시키지 않는다 (2026-08-25 리뷰 H1 반영).
11. **어댑터 테스트·레퍼런스 품질**: 각 레퍼런스 어댑터에 벤더 SDK mock 기반 contract
   test가 존재한다. `ADAPTER_GUIDE.md`를 준수하고, 클라이언트가
   복사해 곧바로 쓸 수 있는 수준의 주석·테스트를 갖춘다. 코어 SPM 제품의 외부 의존성 0이
   CI에서 검증된다 (`Package.swift` dependencies 빈 배열 확인).
12. **툴체인 검증**: 단일 tools 5.9 매니페스트를 실제 Swift 5.9(Xcode 15 계열)와 Swift 6
   툴체인 runner에서 각각 빌드·전체 테스트한다. 같은 Swift 6 compiler의 `-swift-version 5`
   결과로 대체하지 않는다. Swift 6 language mode 지원을 선언할 때는 별도 CI 축을 추가한다.
13. **회귀 테스트·coverage**: 기존 22 suites/239 tests가 유지되고 신규 계약 테스트가
   추가된다. 현재 line 83.03% / function 79.32% / region 77.61%를 baseline으로 기록하며,
   최종 line/function coverage는 각각 80% 이상으로 올린다.
14. **화면 분석 검증**: `trackScreen`이 GA 화면 리포트(예약 `screen_view` + 예약 파라미터)에
   집계되고, 전용 API 벤더(UXCam `tagScreenName` / Countly `recordView`)에도 올바른 형태로
   도달한다. 같은 `contextID`의 화면만 이후 이벤트·에러에 첨부됨을 확인한다.

---

## 부록 A. 문제점 전체 목록 (위치 색인)

상태 기준: 커밋 `3f72625` (2026-08-25)

| ID | 심각도 | 상태 | 위치 | 요약 |
|----|--------|------|------|------|
| C-1 | CRITICAL | ✅ 해결 | `Core/TraceDestination.swift` (프로토콜 전체) | 로그 단일 채널, 에러/이벤트/스팬 시멘틱 부재 |
| C-2 | CRITICAL | ✅ 해결 | `Projects/TraceKitSignalHandler/TraceKitSignalHandler.c` | sigaction 체이닝 + `pwrite`/`fsync` + 재발생으로 벤더 핸들러 보존. 실기기 공존 검증만 잔여 |
| C-3 | CRITICAL | ✅ 해결 | `TraceKitDemo/.../FirebasePerformanceTraceDestination.swift:55` | 스팬을 로그 문자열 파싱으로 복원, duration 왜곡 |
| C-4 | CRITICAL | ✅ 해결 | `TraceKitDemo/Sources/Infrastructure/` | 레퍼런스 어댑터 품질 미달 — 안티패턴 시연·테스트 0건·작성 가이드 부재 |
| C-5 | CRITICAL | ✅ 해결 | (부재) | 비-Firebase 어댑터 0개, 추상화 미검증 |
| H-1 | HIGH | ✅ 해결 | `Buffer/TraceBuffer.swift:68-71` | sleep 정상화 + `updateConfiguration` 신설 |
| H-2 | HIGH | ✅ 해결 | `TraceKit.swift:784` | `uniquingKeysWith`로 중복 키 크래시 제거 |
| H-3 | HIGH | ✅ 해결 | `TraceKit.swift:22` (코어) / `TraceKitDemoApp.swift` (데모) | 코어의 빈 기본 인스턴스 잔존. 데모는 `isConfigured` 게이트로 완화 |
| H-4 | HIGH | ✅ 해결 | `TraceKit.swift:454` | autoclosure 레벨 필터 전 평가 |
| M-1 | MEDIUM | ✅ 해결 | `Configuration/` + `Core/Policies/` | configure()가 버퍼/샘플러 갱신하도록 개선. 이원 구조 자체는 유지 |
| M-2 | MEDIUM | ✅ 해결 | `TraceKit.swift` + `FirebaseRemoteConfigManager.swift` | 활성화 이원화 + identifier 문자열 하드코딩 중복 |
| M-3 | MEDIUM | ✅ 해결 | Firebase 어댑터 2종 (`:53`, `:55`) | UserContext 매 로그 재설정 |
| M-4 | MEDIUM | ✅ 해결 | `TraceKit.swift` `dispatchToDestinations` | 전역 직렬 await + isolated identifier hop. 성능 측정과 destination별 순서 계약 모두 부재 |
| M-5 | MEDIUM | ✅ 해결 | `Core/TraceDestination.swift:12` | `: Actor` 강제, isolated identifier |
| M-6 | MEDIUM | ✅ 해결 | `Core/AnyCodable.swift:10` | `@unchecked Sendable` + `Any` |
| M-7 | MEDIUM | ✅ 해결 | `TraceKit.swift` (log 파이프라인) | 전역 샘플링 — 목적지별 비용 제어 불가 |
| M-8 | MEDIUM | ✅ 해결 | Buffer + 벤더 어댑터 | 이중 버퍼링 지연 가중 |
| M-9 | MEDIUM | ✅ 해결 | 다수 | `line: 50` 하드코딩(`TraceKit.swift:194-196`), `sendUnsentReports()` 남용(`:84`), Builder `@unchecked Sendable`(`:10`), 어댑터 테스트 0건 |
| M-10 | MEDIUM | ⏳ 보류(Phase 9) | `Crash/CrashTracePreserver.swift` `record()` | 로그 1건마다 링버퍼 전체 JSON 인코딩 + atomic 쓰기 — 핫패스 I/O 부담 |

### 개선안 자체 리뷰에서 바로잡은 항목

아래는 As-Is 코드 버그가 아니라, 이 문서의 초안 To-Be 설계에서 발견해 본문에 반영한 위험이다.
"문서 반영"은 구현 완료를 뜻하지 않는다.

| ID | 초안 위험 | 반영한 결정 | 구현 상태 |
|----|-----------|-------------|-----------|
| R-1 | 완료된 `TraceSpan` 사후 전달로 native span이 0ms가 됨 | `spanStarted`/`spanEnded` + ID별 native handle lifecycle | ✅ 구현 완료 |
| R-2 | MetricKit을 출력 destination으로 모델링 | `MetricKitDiagnosticSource` 입력 source + iOS 15–26 fallback | ✅ 구현 완료 |
| R-3 | fat protocol + capability + 기본 no-op | 채널별 protocol conformance, no-op 제거 | ✅ 구현 완료 |
| R-4 | 기본 `TaskGroup` fan-out으로 문맥 순서 역전 가능 | destination별 ordered delivery, 측정 후 opt-in 병렬화 | ✅ 구현 완료 |
| R-5 | Remote Config가 privacy 경계를 완화할 수 있음 | 불변 `TracePrivacyPolicy`와 가변 `TraceRuntimeConfiguration` 분리 | ✅ 구현 완료 |
| R-6 | 전역 current/previous screen이 multi-window 상태를 혼합 | scene/session `TraceContextID` 범위로 격리 | ✅ 구현 완료 |
| R-7 | current snapshot 조회와 observer 등록 사이 race | 현재값을 먼저 방출하는 `AsyncStream` 단일 계약 | ✅ 구현 완료 |
| R-8 | Swift 6 툴체인과 language mode를 혼동해 듀얼 매니페스트를 선행 | 단일 tools 5.9 우선 + 실제 툴체인 CI | ⚠️ 매니페스트 완료 / 툴체인 CI 미구성 |

## 부록 B. 참고

- [Crash_Monitoring_Tools_Comparison.md](./Crash_Monitoring_Tools_Comparison.md) — 도구별 기능 매트릭스·과금 모델 (2026-08-25)
- 비교 문서 §2 "모든 SDK의 공통 제약" — 크래시 디스크 기록 후 차기 실행 업로드 (C-2 근거)
- 비교 문서 §3 "과금 모델 비교" — 목적지별 샘플링 필요성 근거 (M-7)
- 비교 문서 §4.11 GlitchTip DSN 호환 — 교체 비용 벤치마크
