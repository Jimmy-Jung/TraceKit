# iOS 모니터링 도구와 제품 분석 도구 — 기능 및 비교

> 작성자: JunyoungJung · 작성일: 2026-08-25
> 범위: iOS 앱의 크래시·성능 모니터링과 제품 분석 도구. 두 범주는 목적과 데이터가 달라 별도로 비교한다.

---

## 1. 모니터링 도구 전체 비교

| 도구 | 과금 모델 | 무료 티어 | 유료 진입가 (참고) | 크래시 리포팅 | 성능 모니터링 | 셀프호스트 |
|------|-----------|-----------|-------------------|--------------|--------------|-----------|
| **Firebase Crashlytics** | 무료 고정 | 무료 · 영구 | 유료 티어 없음 | ✅ | 별도 SDK (무료) | ❌ |
| **Xcode Organizer / MetricKit** | 무료 고정 | 무제한 | 해당 없음 | ✅ | ✅ | 해당 없음 |
| **Sentry** | 이벤트 수 + seat | ~5k errors/월 · 1 seat · 30일 | 월 $26~ (연간 결제) | ✅ | ✅ | ✅ |
| **GlitchTip** | 셀프호스트 / 호스팅 | 셀프호스트 무제한 | 월 $15~ | ✅ | 제한적 | ✅ |
| **Bugsnag (Insight Hub)** | 이벤트 수 | ~7.5k events/월 | 사용량별 산정 | ✅ | ✅ | ❌ |
| **Raygun** | 이벤트 수 | 14일 트라이얼 | 월 $40~ (연간 결제, 10만 errors/월) | ✅ | ✅ | ❌ |
| **Embrace** | 세션 / MAU | 제한적 | 영업 문의 | ✅ | ✅ | ❌ |
| **bitdrift** | 사용량 | 제한적 | 영업 문의 | ✅ | ✅ | ❌ |
| **Instabug** | seat + 앱 수 | 트라이얼 수준 | 영업 문의 | ✅ | ✅ | ❌ |
| **Datadog RUM (Mobile)** | 세션 수 | 14일 트라이얼 | 세션당 종량제 | ✅ | ✅ | ❌ |
| **New Relic Mobile** | ingest GB + seat | 100GB/월 + full user 1명 | 추가 user 월 $99~ | ✅ | ✅ | ❌ |
| **Countly** | 셀프호스트 / Enterprise | 커뮤니티 에디션 | 영업 문의 | ✅ | 제한적 | ✅ |
| ~~App Center~~ | — | — | — | 2025-03-31 종료 | — | — |

> 가격 · 무료 한도는 2026-08-25 기준 조사값이며 변동이 잦다. 고정 시작가를 공개하지 않는 서비스는 `사용량별 산정` 또는 `영업 문의`로 표기했다.

---

## 2. 모니터링 기능 매트릭스

| 기능 | Crashlytics | Sentry | Bugsnag | Embrace | Datadog | New Relic | Apple 기본 |
|------|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 스택 트레이스 · 심볼리케이션 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 소스 코드 라인 인라인 표시 | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ | ✅ |
| 이슈 그룹핑 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 커스텀 그룹핑 규칙 (fingerprint) | ❌ | ✅ | 제한적 | ❌ | ❌ | ❌ | ❌ |
| 자동 breadcrumb | 제한적 | ✅ | ✅ | ✅ | ✅ | 제한적 | ❌ |
| 수동 로그 · custom key | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| View Hierarchy 캡처 | ❌ | ✅ | ❌ | ✅ | ❌ | ❌ | ❌ |
| 크래시 시점 스크린샷 | ❌ | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ |
| OOM · watchdog 종료 감지 | ❌ | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ |
| App Hang / ANR 감지 | 약함 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Non-fatal 에러 수집 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| Crash-free rate 지표 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| 릴리스별 안정성 비교 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Regression 감지 | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| 원인 커밋 추정 | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| App Start 계측 | 별도 SDK | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 네트워크 요청 계측 | 별도 SDK | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 앱↔백엔드 분산 트레이싱 | ❌ | ✅ | ❌ | ❌ | ✅ | ✅ | ❌ |
| Session Replay | ❌ | ✅ (월 50회 포함, 추가 사용량 과금) | ❌ | ✅ | ✅ | ❌ | ❌ |
| 전 세션 캡처 (샘플링 없음) | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ |
| 프로파일링 | ❌ | ✅ (유료) | ❌ | ❌ | ✅ | ✅ | ✅ |
| 유저 피드백 수집 | ❌ | ✅ | ❌ | ❌ | ❌ | ❌ | ✅ |
| 알림 · 이슈 트래커 연동 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| BigQuery / 원시 데이터 export | ✅ (BigQuery 비용 별도) | ✅ | ✅ | ✅ | ✅ | ✅ | API |

### 모든 SDK의 공통 제약

- **fatal crash는 즉시 네트워크 전송을 보장할 수 없다.** 프로세스 종료 뒤에도 남도록 디스크에 기록한 뒤, 이후 실행에서 업로드하는 방식이 일반적이다. non-fatal 이벤트의 전송 시점은 SDK의 flush 정책에 따른다.
- **pre-main 크래시는 서드파티 SDK의 수집을 보장할 수 없다.** dyld 프레임워크 로딩 실패, 코드 서명 불일치, static initializer 크래시 등은 App Store Connect / Xcode Organizer의 크래시 리포트로 별도 확인한다. MetricKit은 subscriber 등록 후 진단 페이로드를 앱 실행 중 수신한다.

---

## 3. 모니터링 과금 모델 비교

가격 숫자보다 과금 축이 장기 비용을 결정한다.

| 과금 축 | 해당 도구 | 비용 증가 요인 |
|---------|-----------|----------------|
| 무료 고정 | Crashlytics, Apple 기본 | 없음 |
| 이벤트 · 에러 수 | Sentry, Bugsnag, Raygun | **크래시 발생량.** 크래시 루프 시 한도 급소진 |
| 세션 수 | Datadog RUM, Embrace | 유저 수 · 앱 실행 빈도 |
| 데이터 ingest (GB) | New Relic | 로그 볼륨. 디버깅용 로그 증설이 곧 비용 |
| seat (인원) | Instabug, New Relic | 팀 규모 |
| 인프라 자부담 | Sentry 셀프호스트, GlitchTip, Countly | 서버 비용 + 운영 시간 |

이벤트 과금 도구는 **앱이 불안정할수록 비용이 오르는 구조**다. spending cap 설정으로 상한을 두거나 초과분 드롭 정책을 선택할 수 있다.

---

## 4. 도구별 기능 상세

### 4.1 Firebase Crashlytics

Crashlytics의 크래시 리포트 수집에는 유료 티어가 없다. Firebase 플랫폼의 한 제품이며 Blaze(종량제) 플랜에서도 Crashlytics 자체는 과금 대상이 아니다.

- 크래시 리포팅, 스택 트레이스, **dSYM 자동 업로드 · 심볼리케이션**
- 이슈 그룹핑 — 동일 원인 묶어 빈도 · 영향 유저 수 집계
- **Crash-free users / sessions** 지표 (릴리스별 추이)
- **Velocity alert** — 급증하는 신규 크래시 자동 알림
- **Regression 감지** — 닫은 이슈 재발 시 자동 재오픈
- **Non-fatal 기록** `recordError(_:)` — 죽지 않은 에러도 수집
- **Custom keys** `setCustomValue(_:forKey:)` — 크래시 시점 앱 상태 스냅샷
- **Custom log** `Crashlytics.log(_:)` — 수동 breadcrumb
- User ID 지정 → 특정 유저 크래시 추적
- **Analytics 연동 breadcrumb** — Firebase Analytics가 함께 설치된 경우 화면 전환 · 이벤트가 크래시 직전 타임라인에 자동 표시
- **App Quality Insights** — Xcode 내에서 크래시 조회 후 소스 라인으로 점프
- BigQuery export, Slack · Jira · PagerDuty 연동

#### 함께 쓰이는 Firebase 모니터링 제품

| 제품 | 기능 |
|------|------|
| **Performance Monitoring** | 앱 시작(cold/warm) · 화면 렌더링(느린 프레임 · 프리즈 프레임) · HTTP 요청 자동 trace, 커스텀 trace |
| **Remote Config** | 재배포 없이 값 · 동작 변경, 조건 타겟팅, Rollouts(점진 배포 + 영향 지표 모니터링). 기능 플래그로 크래시 유발 기능을 원격 차단하고 필요 시 수동 롤백 |
| **App Distribution** | 심사 없이 즉시 베타 빌드 배포 |
| **Cloud Messaging (FCM)** | 푸시 알림, 무료(서비스 한도·정책 적용) |

> BigQuery export는 Crashlytics 자체 과금과 별개다. 배치 export는 사용할 수 있으나, 실시간 export는 Blaze 플랜이 필요하고 BigQuery 저장·쿼리 비용이 발생할 수 있다.

> Firebase Dynamic Links는 2025-08-25 종료됐다.

---

### 4.2 Sentry

에러 중심에서 관측 전반으로 확장. 오픈소스이며 셀프호스트 가능.

#### 플랜 구조

| 플랜 | 대략 비용 | 주요 차이 |
|------|-----------|-----------|
| Developer | $0 | 1 seat, ~5k errors/월, 30일 보관 |
| Team | 월 $26~ (연간 결제) / $29~ (월 결제) | 무제한 seat, 이벤트 쿼터 상향, 90일 보관 |
| Business | 월 $80~ (연간 결제) / $89~ (월 결제) | 커스텀 대시보드, 인사이트, SSO |
| Enterprise | 영업 문의 | SLA, 데이터 레지던시, 감사 로그 |
| 셀프호스트 | $0 + 인프라비 | Docker Compose 기반 배포 가능. 지원 기능·운영 요건은 버전별 확인 필요 |

기술 기능은 대부분 무료 티어(Developer)에 포함된다. 무료 티어에도 Session Replay 월 50회가 포함되며, 유료는 이벤트 한도·보관 기간·추가 사용량·Profiling 등의 범위를 확장한다.

#### 크래시 · 에러 모니터링
- 크래시 + handled 예외 + non-fatal 전부 수집
- 스택 트레이스, dSYM 심볼리케이션, **소스 코드 컨텍스트**(실제 코드 라인을 스택에 인라인 표시)
- 이슈 그룹핑 + **커스텀 fingerprint 규칙**
- **자동 breadcrumb**:
  - UIViewController 라이프사이클 (거쳐온 화면 경로)
  - 네트워크 요청 (URL · 상태코드 · 소요시간)
  - 콘솔 로그 (`NSLog`)
  - 유저 터치 · 제스처
  - 시스템 이벤트 (메모리 경고, 배터리, 화면 회전, 백그라운드 진입)
- **View Hierarchy 캡처** — 크래시 시점 UI 트리 스냅샷
- **Screenshot 캡처** — 크래시 직전 화면 (옵트인, PII 마스킹)
- **OOM · watchdog termination 감지** — 시스템이 죽여 크래시 로그가 남지 않는 유형
- **App Hang 감지** — 메인스레드 2초+ 블록
- **Release Health** — crash-free rate, 릴리스 채택률, 세션 추적
- **Suspect Commit** — Git 연동으로 원인 커밋 추정 및 작성자 자동 할당
- Tags · Context · User 컨텍스트, 임의 Attachment
- Alert rules, CODEOWNERS 기반 담당자 지정

#### 성능 · 트레이싱
- **분산 트레이싱** — 앱 요청을 백엔드까지 단일 트레이스로 연결
- **App Start 트랜잭션** — cold/warm start를 span 단위로 분해
- Slow / Frozen frames
- 네트워크 · Core Data · File I/O 자동 계측
- 커스텀 transaction · span

#### 유료·종량제 비중 기능
Profiling(함수 단위 CPU 시간), 추가 Session Replay 사용량, Logs, AI 이슈 분석, Uptime · Cron Monitoring.

---

### 4.3 Xcode Organizer + MetricKit (Apple 기본)

Xcode Organizer는 별도 SDK 없이 배포 빌드의 크래시 리포트를 제공한다. MetricKit은 시스템 프레임워크이지만 `import MetricKit`과 subscriber 등록이 필요하다.

#### Xcode Organizer
- **Crashes** — App Store / TestFlight 배포분, 자동 심볼리케이션 · 그룹핑
- **Hangs** — 응답 없음 이벤트, 지속 시간별 분류
- **Launch Time** — 앱 시작 시간 백분위(p50/p90), 버전별 추이
- **Energy / Disk Writes / Memory / Termination** — 배터리 소모, 디스크 쓰기, 강제 종료 사유 분류
- **Feedback** — TestFlight 테스터 의견 + 크래시 첨부

#### MetricKit (`import MetricKit`)
앱이 코드로 직접 진단 페이로드를 수신해 임의 서버로 전송 가능.

- `MXCrashDiagnostic` — 예외 타입 · 시그널 · 백트레이스
- `MXHangDiagnostic` — 멈춤
- `MXCPUExceptionDiagnostic` — CPU 과사용
- `MXDiskWriteExceptionDiagnostic` — 디스크 쓰기 초과
- 메트릭 — 실행 시간, 메모리 피크, 네트워크 전송량, 애니메이션 hitch율, 배터리

#### 제약
- 유저가 "iPhone 분석 공유"에 **옵트인**해야 수집
- Simulator가 아닌 실제 기기에서 수신을 검증한다. 배포 빌드의 Organizer 지표와 개발 중 MetricKit 수신 결과는 별도로 해석한다.
- metric은 최대 일 단위로 전달된다. 단, diagnostic payload는 iOS 15+에서 사용 가능해지면 즉시 전달될 수 있다.

---

### 4.4 Bugsnag (Insight Hub / SmartBear)

- 릴리스별 **Stability score** 중심 UX
- breadcrumb, 세션 추적
- handled / unhandled 예외 구분
- 릴리스 간 안정성 비교
- 성능 모니터링 — 앱 시작, 화면 로드, 네트워크
- 커스텀 metadata

**과금:** 이벤트 수 기준. 무료 ~7.5k events/월.

---

### 4.5 Raygun

- Crash Reporting + Real User Monitoring + APM 3개 제품
- 에러 그룹핑 · 심볼리케이션 · breadcrumb
- 영향 유저 추적
- 배포 추적

**과금:** 이벤트 수 기준. 제품별 별도 과금.

---

### 4.6 Embrace

모바일 전용 관측 플랫폼.

- **샘플링 없이 전 세션 캡처** → User Timeline으로 세션 전체 재구성
- 크래시 · ANR/hang · 네트워크 · 로그 · 유저 액션 통합 타임라인
- 앱 시작 성능 상세 분해
- 이슈별 영향 유저 정밀 추적
- Session Replay

**과금:** 세션 / MAU 기준.

**특징:** 전 세션 캡처 구조라 **재현 불가 · 산발적 이슈** 추적에 강하다. 대신 데이터 볼륨이 크고 가격대가 높다.

---

### 4.7 bitdrift

신흥 모바일 관측 도구.

- 기기에서 **온디맨드 실시간 로그 스트리밍** — 평소엔 로컬 링 버퍼에만 기록, 필요 시 원격 명령으로 회수
- 실시간 세션 추적
- 크래시 · 성능 계측

**과금:** 사용량 기반.

**특징:** "평소엔 안 보내고 필요할 때 가져온다"는 접근으로 데이터 볼륨을 억제한다. 로그 회수 명령이 도달하려면 앱이 실행 중이어야 한다.

---

### 4.8 Instabug

- **인앱 버그 신고** — 흔들어서 신고, 스크린샷 주석
- 크래시 리포팅
- App Performance Monitoring
- 유저 세션 리플레이
- 인앱 설문 · NPS

**과금:** seat + 앱 수 기준.

**특징:** 강점이 크래시 자체보다 **유저 피드백 수집 파이프라인**에 있다.

---

### 4.9 Datadog RUM (Mobile)

풀스택 관측 플랫폼의 모바일 모듈.

- 크래시 리포팅 + 심볼리케이션
- 세션 · 뷰 · 액션 · 리소스 · 에러 계층 추적
- **앱 → 백엔드 엔드투엔드 트레이스** (APM 모듈 연동)
- Session Replay (모바일)
- 실시간 대시보드 · 알림 · 이상탐지
- 로그 · 인프라 · APM과 단일 화면 통합

**과금:** RUM 세션 수 기준 종량제. 로그 · APM · 인프라 모듈은 각각 별도 과금.

**특징:** 가치가 **앱 지연과 백엔드 서비스를 잇는 상관분석**에 집중돼 있다. 자체 백엔드가 없으면 이 부분이 활용되지 않는다.

---

### 4.10 New Relic Mobile

- 크래시 분석 · 심볼리케이션
- HTTP 요청 성능, 느린 화면 추적
- 핸들링된 예외 추적
- 분산 트레이싱 (백엔드 연동)
- **NRQL** — SQL 유사 쿼리로 임의 분석

**과금:** 데이터 ingest(월 100GB 무료) + user seat(full user 1명 무료, 추가 시 월 $99~).

**특징:** 무료 티어가 관대한 편이나 ingest 기준 과금이라 **로그 볼륨에 따라 비용 예측이 어렵다.**

---

### 4.11 셀프호스트 계열

| 서비스 | 기능 | 비고 |
|--------|------|------|
| **Sentry 셀프호스트** | Sentry 데이터 자체 운영 | Docker Compose 기반 배포. 지원 기능·운영 요건은 버전별 확인 필요 |
| **GlitchTip** | 경량 Sentry 대안. **Sentry SDK 그대로 사용 가능**(API 호환) — DSN만 교체 | 리소스 요구량 작음. 호스팅 플랜도 제공 |
| **Countly** | 분석 + 크래시 통합, Lite 셀프호스트 | Lite는 비상업 오픈소스 라이선스. 상용·지원 필요 시 Enterprise를 검토 |

공통적으로 비용은 인프라비로 고정되나 **운영 시간이 든다.**

---

## 5. 제품 분석 도구

제품 분석은 사용자의 행동·전환·리텐션을 이해하기 위한 도구다. 크래시 스택 트레이스나 심볼리케이션을 제공하지 않으므로, 모니터링 도구를 대체하지 않는다. Session Replay를 제공하는 제품도 있지만, UX 흐름을 재현하는 기능이지 크래시 원인을 심볼리케이션하는 기능은 아니다.

| 도구 | 주된 목적 | 무료·공개 시작점 (2026-08-25) | 모니터링과의 관계 |
|------|-----------|--------------------------------|------------------|
| **Firebase Analytics** | 자동·커스텀 이벤트, 퍼널, 리텐션, 코호트 분석 | 무료 | Crashlytics와 함께 사용하면 크래시 직전 행동 breadcrumb을 보강 |
| **Mixpanel** | 행동 기반 이벤트 분석, 퍼널·리텐션·경로 분석 | 월 100만 events 무료 | 모니터링 도구와 병행. 크래시 원인 분석에는 사용하지 않음 |
| **Amplitude** | 이벤트 기반 제품 분석, 퍼널·리텐션·여정 분석 | 월 200만 events 무료 | Crashlytics·Sentry 등과 병행. Replay·Feature Flag·웹 실험은 별도 도입 판단 |
| **PostHog** | 행동 분석, Replay, Feature Flag·실험·설문 | Analytics 월 100만 events, Replay 월 5천 recordings 무료 | 모니터링 도구와 병행. Cloud 외에 셀프호스트 선택지 제공 |
| **Heap** | 자동 이벤트 수집 기반의 여정·퍼널·Replay 분석 | 월 1만 sessions 무료 | 이벤트 설계를 늦춰도 과거 행동을 탐색할 수 있으나, 핵심 전환 이벤트의 명시적 정의는 여전히 필요 |
| **UXCam** | 모바일 UX 분석, 세션 리플레이·히트맵·화면 흐름 | 14일 전체 기능 체험 후 사용량별 견적 | 크래시 원인보다 화면·터치·이탈 맥락 파악에 적합 |
| **Pendo** | 제품 채택 분석, 앱 내 가이드, NPS·피드백 | Free: 최대 500 MAU | 크래시 분석 대신 기능 도입과 사용자 교육·피드백 운영에 적합 |
| **Countly** | 분석·크래시·성능·푸시를 함께 제공, 데이터 소유 | Lite 셀프호스트 무료(비상업 라이선스) | 통합 도구지만 크래시 심층 분석은 전용 모니터링 도구와 비교해 확인 필요 |

### 5.1 Firebase Analytics

- 자동 이벤트(`first_open`, `session_start`, `screen_view` 등), 커스텀 이벤트 500종, User properties 25개
- 퍼널 · 리텐션 · 코호트 분석(Explorations)
- BigQuery export 지원. BigQuery 저장·쿼리 비용은 별도
- Crashlytics와 함께 설치하면 화면 전환·이벤트를 크래시 breadcrumb으로 활용 가능

### 5.2 Mixpanel

- 이벤트 트래킹 + 유저 프로퍼티
- **Funnels** — 단계별 전환율 · 이탈 지점
- **Retention** — 코호트 리텐션 곡선
- **Flows** — 유저가 실제로 거친 경로 시각화
- **Insights** — 임의 차트 · 대시보드
- **Cohorts** — 행동 기반 동적 세그먼트
- **Impact** — 기능 도입 전후 지표 변화 측정
- **Experiments** — A/B 테스트 결과 분석
- Session Replay, Warehouse Connectors, Data export API

**모니터링 관점의 한계:** 크래시 리포팅 제품이 아니므로 스택 트레이스·심볼리케이션·크래시 그룹핑을 제공하지 않는다. Swift SDK의 기본 이벤트 flush 주기는 60초이며, 필요하면 `flush()`로 즉시 전송할 수 있다.

### 5.3 Amplitude

- 이벤트 기반의 **퍼널 · 리텐션 · 코호트 · 사용자 여정** 분석
- iOS Swift SDK와 iOS Session Replay 플러그인을 제공
- Free에는 월 200만 events와 Analytics·Session Replay·Feature Flag·웹 실험이 포함된다. 데이터량 또는 고급 요구사항은 Plus/Growth/Enterprise 조건을 확인한다.
- 행동 분석, UX Replay, Feature Flag를 한 제품군에서 검토하려는 팀에 적합하다. 모바일 앱의 네이티브 실험 범위는 출시 전 해당 플랜과 SDK 지원 범위를 다시 확인한다.

### 5.4 PostHog

- 이벤트·사용자 식별, **퍼널 · 리텐션 · 코호트**, Session Replay, Feature Flag, 실험, 설문을 iOS SDK에서 지원한다.
- Cloud는 제품별 사용량 과금이다. 무료 한도는 Analytics 월 100만 events, Session Replay 월 5천 recordings이다.
- Docker Compose 기반 **셀프호스트**를 지원하지만, 공식 문서상 무료 플랜 기능만 제공하며 공식 지원·가용성 보장은 포함되지 않는다.

### 5.5 Heap

- iOS SDK에서 자동 이벤트 수집을 지원해, 사전에 모든 이벤트를 설계하지 않았더라도 화면·탭·행동을 나중에 탐색할 수 있다.
- 여정 · 퍼널 · Session Replay 분석에 초점이 있다.
- Free는 월 1만 sessions, 핵심 차트와 6개월 데이터 보관을 제공한다. Growth 이상은 설치 후 견적 또는 영업 문의 조건을 확인한다.
- 자동 수집은 보조 수단이다. KPI·전환 이벤트와 이벤트 이름·프로퍼티 계약은 명시적으로 유지한다.

### 5.6 UXCam

- 모바일 UX 중심: **세션 리플레이, 터치·화면 흐름, 히트맵, 이벤트 분석**으로 이탈 구간을 찾는다.
- 공개 영구 무료 티어 대신 14일 전체 기능 체험을 제공하며, 이후에는 사용량 기반 맞춤 견적이다.
- Replay 도입 시 입력 필드·개인정보가 노출되지 않도록 마스킹 설정, 동의, 보관 기간을 별도로 검토한다.

### 5.7 Pendo

- 제품 사용 분석과 함께 **앱 내 가이드, NPS·피드백, 사용자 채택 관리**를 제공한다.
- Free는 웹·모바일 app key를 지원하며 최대 500 MAU까지 사용할 수 있다. 유료는 MAU·기능 기준으로 영업 문의가 필요하다.
- 기능을 출시한 뒤 사용자가 발견·이해·완료하는 흐름을 운영할 때 적합하다.

### 5.8 Countly

- 이벤트 · 세션 · 화면 분석, 사용자 프로필, 크래시 · 성능, 푸시, A/B 테스트, 설문·NPS를 한 제품에서 제공한다.
- Lite는 **비상업 오픈소스 라이선스의 무료 셀프호스트** 옵션이다. 상용 사용, 지원, private cloud 또는 관리형 cloud는 Enterprise/Flex 조건을 확인한다.
- 데이터 소유와 온프레미스 운영이 핵심 요구사항일 때 후보가 된다. 운영 인력·백업·업데이트 비용도 함께 산정한다.

### 5.9 제품 분석 도입 전 공통 확인

- KPI → 이벤트 이름 → 프로퍼티 → 사용자 식별 규칙을 먼저 정의한다. 도구의 자동 수집은 이 계약을 대체하지 않는다.
- Session Replay·자동 수집은 화면 정보와 행동 데이터를 전송할 수 있다. 개인정보 마스킹, 사용자 동의, 보관 기간, 데이터 리전 및 삭제 절차를 제품별 설정과 함께 검토한다.
- Feature Flag·실험 기능은 분석 도구의 부가 기능이다. 배포 제어·안전한 롤백을 위해서는 현재 사용 중인 릴리스 프로세스와 연동 가능 여부를 검증한다.

---

## 6. 모니터링 축별 우위

| 축 | 우위 도구 | 비용대 |
|----|-----------|--------|
| 무료 크래시 리포팅 | **Crashlytics** | $0 |
| 크래시 컨텍스트 깊이 (breadcrumb · View Hierarchy · OOM) | **Sentry** | $0~ |
| pre-main · 시스템 종료 확인 | **Xcode Organizer / MetricKit** | $0 |
| 재현 불가 · 산발 이슈 | **Embrace** (전 세션 캡처), **bitdrift** (온디맨드 로그) | 고가 |
| 앱↔백엔드 상관분석 | **Datadog**, **New Relic** | 고가 |
| 릴리스 안정성 관리 UX | **Bugsnag** (Stability score) | 중가 |
| 유저 피드백 수집 | **Instabug** | 고가 |
| 데이터 소유 · 프라이버시 | **Sentry 셀프호스트**, **GlitchTip** | 인프라비 |

---

## 7. 제품 분석 축별 우위

| 축 | 우위 도구 | 비용대 |
|----|-----------|--------|
| Firebase 생태계 연동 · 기본 분석 | **Firebase Analytics** | $0 |
| 행동 분석 UI · 퍼널 · 리텐션 · 경로 탐색 | **Mixpanel** | $0~ |
| 행동 분석 · Replay · Feature Flag · 웹 실험 | **Amplitude** | $0~ |
| 행동 분석 · Replay · Feature Flag · 실험 · 셀프호스트 | **PostHog** | $0~ / 인프라비 |
| 자동 수집 기반의 사후 행동 탐색 | **Heap** | $0~ |
| 모바일 화면·터치 UX 재현 | **UXCam** | 체험 후 견적 |
| 제품 채택 · 앱 내 가이드 · NPS 운영 | **Pendo** | $0~ |
| 데이터 소유 · 온프레미스 통합 분석 | **Countly** | 인프라비 / 영업 문의 |
| 크래시 원인·성능 분석 | 제품 분석 도구가 아닌 **모니터링 도구**를 선택 | 도구별 상이 |

> 실무에서는 Crashlytics + Firebase Analytics 또는 Sentry + Mixpanel처럼 두 범주를 함께 사용한다. 한 도구를 다른 범주의 대체재로 비교하지 않는다.

---

## 참고

- 가격 · 무료 한도는 **2026-08-25 기준 조사값**이며 변동이 잦다. "영업 문의" 표기 항목은 공개가가 없어 추정치다. 결제 전 각 서비스 공식 가격 페이지에서 재확인할 것.
- 가격 숫자보다 **과금 모델**(이벤트 수 / 세션 수 / ingest GB / seat)이 안정적이므로 장기 판단은 과금 축을 기준으로 하는 편이 낫다.

### 공식 확인 출처

| 항목 | 출처 |
|------|------|
| Firebase 가격 · Crashlytics BigQuery export · Remote Config Rollouts | [Firebase pricing](https://firebase.google.com/pricing) · [BigQuery export](https://firebase.google.com/docs/crashlytics/bigquery-export) · [Rollouts](https://firebase.google.com/docs/remote-config/rollouts) |
| Sentry 가격 · Apple SDK 기능 · 셀프호스트 | [Pricing](https://sentry.io/pricing/) · [Apple SDK configuration](https://docs.sentry.io/platforms/apple/configuration/options/) · [Self-hosted](https://develop.sentry.dev/self-hosted/) |
| Xcode Organizer · MetricKit | [MXMetricManager](https://developer.apple.com/documentation/metrickit/mxmetricmanager) · [crash reports](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs) |
| Raygun · New Relic | [Raygun pricing](https://raygun.com/pricing) · [New Relic pricing](https://newrelic.com/pricing) |
| Firebase Analytics · Mixpanel | [Firebase Analytics](https://firebase.google.com/docs/analytics) · [Mixpanel pricing](https://docs.mixpanel.com/docs/pricing) · [Mixpanel Swift SDK](https://docs.mixpanel.com/docs/tracking-methods/sdks/swift) |
| Amplitude | [Pricing](https://amplitude.com/pricing) · [iOS Swift SDK](https://amplitude.com/docs/sdks/analytics/ios/ios-swift-sdk) · [iOS Replay SDK](https://amplitude.com/docs/sdks/session-replay/session-replay-ios-plugin) |
| PostHog | [Pricing](https://posthog.com/pricing) · [iOS SDK](https://posthog.com/docs/libraries/ios) · [Self-host](https://posthog.com/docs/self-host) |
| Heap | [Pricing](https://www.heap.io/pricing) · [iOS quick start](https://developers.heap.io/docs/ios) |
| UXCam | [Pricing](https://uxcam.com/pricing) · [iOS SDK](https://developer.uxcam.com/docs/ios) |
| Pendo | [Pricing](https://www.pendo.io/pricing/) · [Supported mobile frameworks and OS versions](https://support.pendo.io/hc/en-us/articles/360031861572-Supported-mobile-frameworks-and-operating-system-versions) · [Mobile SDK data collection](https://support.pendo.io/hc/en-us/articles/360053369051-Mobile-SDK-data-collection) |
| Countly | [Pricing](https://countly.com/pricing/) · [iOS SDK](https://github.com/Countly/countly-sdk-ios) · [Lite server](https://github.com/Countly/countly-server) |
