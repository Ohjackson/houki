# Houki

**Houki**(ほうき, 일본어로 *빗자루*)는 Mac에 쌓이는 개발 찌꺼기(git 작업 폴더, iOS 시뮬레이터와 런타임)를 규칙대로 찾아 정리하고, 디스크 여유 공간을 지켜보는 macOS 메뉴바 앱입니다.

[English](README.md)

> 스크린샷 준비 중
> <!-- ![Houki 팝오버](docs/screenshot.png) -->

## 하는 일

정리 규칙은 **모듈** 단위로 나뉘고, 모든 모듈은 같은 네 단계로 동작합니다.

1. **감지(scan)**: 규칙에 맞는 항목을 찾습니다.
2. **계획(plan)**: 지울 항목, 이유, 확보할 용량을 목록으로 만듭니다. 이 단계에서는 아무것도 바꾸지 않습니다.
3. **실행(apply)**: 계획대로 지웁니다. 실행 직전에 계획을 다시 계산해서, 그사이 상태가 바뀐 항목은 건너뜁니다.
4. **기록(log)**: 무엇을 언제 지웠고 몇 바이트를 확보했는지 남깁니다.

| 모듈 | ID | 하는 일 |
| --- | --- | --- |
| 시뮬레이터 | `simulators` | iPhone·iPad·Apple Watch를 최신 런타임에 1대씩 남기고, 예전 기기·오래된 임시 시뮬레이터·쓸 수 없는 시뮬레이터·예전 런타임을 지웁니다 |
| 작업 폴더 | `worktrees` | 병합됐고, 깨끗하고, 쓰는 프로세스가 없고, 한동안 손대지 않은 git 작업 폴더를 지웁니다. 브랜치는 남깁니다 |
| 디스크 | `disk` | 여유 공간이 부족하면 알립니다. 아무것도 지우지 않습니다 |

처음에는 모든 모듈이 **preview(미리보기)** 모드입니다. 모드를 바꾸기 전에는 계획만 보여 줍니다.

## 요구 사항

- macOS 14 이상
- Xcode 16 이상 (Swift 6)
- 앱 프로젝트 생성용 [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## 설치 (소스 빌드)

```bash
git clone https://github.com/Ohjackson/houki.git
cd houki

# 명령줄 도구
swift build -c release
cp .build/release/houki /usr/local/bin/

# 메뉴바 앱
cd App
xcodegen generate
xcodebuild -project Houki.xcodeproj -scheme Houki -configuration Release -derivedDataPath ../build/DerivedData build
cp -R ../build/DerivedData/Build/Products/Release/Houki.app /Applications/
```

앱은 `xcrun simctl`, `git`, `lsof`, `ps`, `du`를 실행해야 해서 샌드박스를 쓰지 않습니다. 애드혹 서명이라 처음에는 우클릭 → **열기**로 실행하세요.

처음 실행하면 팝오버나 **설정 → 일반**에서 프로젝트 폴더를 고르세요. 그 폴더 안(기본 2단계 깊이)의 git 저장소에서 작업 폴더를 찾습니다.

## 메뉴바 앱

- **아이콘**: 빗자루. 정리할 항목이 있으면 점이 붙고, 디스크가 위험하면 빨간색이 됩니다.
- **팝오버**: 디스크 여유 공간 막대, 모듈별 카드(**미리보기**로 항목과 이유 펼치기, **정리** 버튼), 남기는 시뮬레이터와 런타임 버전, 최근 기록.
- **설정**: 모듈 켜기/끄기, 모듈별 모드, 기준 일수, 프로젝트 폴더 추가/삭제, 지우지 않을 항목, 로그인 시 실행.
- **주기 실행**: 앱을 켤 때, 하루 한 번, 그리고 팝오버를 열 때 전체를 검사합니다. 디스크 여유 공간은 비용이 거의 없고 빨리 줄 수 있어서 1시간마다 확인합니다.
- **알림**: 새 계획이 생기면 “iOS 27.3 installed → clean 3 old simulators and 8 GB runtime” 같은 알림을 보냅니다. `confirm` 모드면 알림의 **정리** 버튼으로 바로 실행할 수 있고, `auto` 모드면 실행 결과만 알립니다.

## 명령줄

```text
houki scan  [--module <id>] [--root <path>] [--sizes] [--json]
houki plan  [--module <id>] [--root <path>] [--json] [--verbose]
houki apply [--module <id>] [--root <path>] [--yes]
houki log   [--limit N] [--json]
houki config show | mode <module> <preview|confirm|auto> | add-root <path> | remove-root <path>
```

- `plan`은 아무것도 바꾸지 않습니다. `--verbose`를 붙이면 남기기로 한 항목과 이유도 보여 줍니다.
- `apply`는 계획을 보여 주고 확인을 받은 뒤 실행합니다(`--yes`면 확인 생략). `preview` 모드 모듈은 건너뜁니다.
- `--root`는 그 실행에서만 프로젝트 폴더를 추가합니다.
- CLI와 앱은 같은 설정·기록 파일을 씁니다.

## 모듈 규칙

### 시뮬레이터 (`simulators`)

- **남기는 기기**: 플랫폼별 최신 런타임에 iPhone, iPad, Apple Watch를 1대씩 접두어를 붙인 이름(`Houki iPhone`, `Houki iPad`, `Houki Apple Watch`)으로 남깁니다. 기종은 그 런타임이 지원하는 기종 중 규칙의 이름 패턴에 맞는 가장 최신 모델입니다(iPhone: `iPhone N Pro`, iPad: `iPad Pro 13-inch`, Apple Watch: `Apple Watch Ultra`). Watch는 남기는 iPhone과 짝을 맺습니다. 규칙(`keepers`)을 바꾸거나 기존 시뮬레이터를 대신 쓰게(`designatedKeepers`) 할 수 있습니다.
- **새 런타임이 설치되면** (예: iOS 27.2 → 27.3)
  1. 새 런타임에 남길 기기를 만듭니다.
  2. 예전 런타임의 남기던 기기를 지웁니다.
  3. 예전 런타임에 켜져 있거나 아직 필요한 기기가 없으면 런타임을 지웁니다(`simctl runtime delete`). 있으면 다음 검사까지 미룹니다.
- **임시 시뮬레이터**(남기는 기기도 아니고 지우지 않을 목록에도 없는 기기): 꺼진 채로 `staleDays`(기본 1일)가 지나면 지웁니다. 마지막 사용 시각은 기기 데이터 폴더(`~/Library/Developer/CoreSimulator/Devices/<UDID>`)의 수정 시각과 simctl의 `lastUsedAt` 중 늦은 쪽입니다.
- **쓸 수 없는 시뮬레이터**(런타임이 없어진 것): `simctl delete unavailable`로 지웁니다.
- 용량은 기기 데이터 폴더와 `simctl runtime list -j`의 크기로 계산합니다.

### 작업 폴더 (`worktrees`)

- 프로젝트 폴더 아래(기본 깊이 2)의 git 저장소를 찾고, `git worktree list --porcelain`으로 작업 폴더를 모읍니다. 메인 작업 폴더는 대상이 아닙니다.
- **기준 브랜치**: `main`, 없으면 `master` (설정에서 변경 가능, `origin/main` 같은 리비전도 가능).
- 아래 조건을 **모두** 만족해야 지웁니다.
  1. **병합됨**: 브랜치가 기준 브랜치의 조상이거나(`git merge-base --is-ancestor`), 모든 커밋의 변경이 이미 들어가 있습니다(`git cherry`에 `+`가 없음).
  2. **깨끗함**: `git status --porcelain`이 비어 있습니다.
  3. **쓰지 않음**: 그 폴더를 작업 디렉터리로 쓰거나 안의 파일을 연 프로세스가 없습니다(검사마다 시스템 전체 `lsof` 한 번).
  4. **유휴**: `idleDays`(기본 1일) 동안 바뀌지 않았습니다.
- 1, 3, 4번은 만족하지만 커밋하지 않은 변경이 있으면 **확인 필요**로만 보여 주고, 어떤 모드에서도 지우지 않습니다.
- `git worktree remove`(서브모듈 등으로 필요할 때만, 깨끗한 폴더에 한해 `--force`) 후 `git worktree prune`을 실행합니다. **브랜치는 남깁니다.**
- 작업 폴더 이름 끝 숫자와 같은 숫자로 끝나는 시뮬레이터(폴더 `107` ↔ 시뮬레이터 `XX-107`)는 계획에 "관련 시뮬레이터"로 함께 표시합니다. 실제 삭제 여부는 시뮬레이터 규칙을 따릅니다.

### 디스크 (`disk`)

- 데이터 볼륨의 여유 공간(`volumeAvailableCapacityForImportantUsage`)을 읽습니다.
- `warnBytes`(기본 100GB) 미만이면 경고, `criticalBytes`(기본 30GB) 미만이면 위험입니다. 상태가 나빠질 때만 알림을 보냅니다.
- `houki scan --sizes`로 폴더 크기를 `sizes.jsonl`에 기록합니다(기본: 홈 폴더 바로 아래와 각 프로젝트 폴더 바로 아래). 12시간 이상 떨어진 기록이 두 개 생기면 `houki plan`이 가장 많이 늘어난 곳 5개를 보여 줍니다. 홈 폴더 전체를 재는 데 1분 가까이 걸려서 앱은 백그라운드에서 하지 않습니다.
- 아무것도 지우지 않습니다.

## 안전장치

- 켜져 있는 시뮬레이터와 프로세스가 쓰는 폴더는 어떤 규칙으로도 지우지 않습니다.
- `xcodebuild`가 실행 중이면 그 회차의 시뮬레이터 정리를 건너뛰고 이유를 기록합니다.
- 처음 설치하면 모든 모듈이 `preview` 모드입니다. 바꾸기 전에는 아무것도 지우지 않습니다.
- 실행 직전에 계획을 다시 계산하고, 상태가 바뀐 항목은 건너뜁니다.
- 커밋하지 않은 변경이 있는 작업 폴더는 지우지 않습니다.
- 지운 것은 모두 `history.jsonl`에 남깁니다.
- 테스트는 미리 저장한 명령 출력만 쓰며, 실제 시뮬레이터나 폴더를 건드리지 않습니다.

## 파일

모든 파일은 `~/Library/Application Support/Houki/`에 있습니다(`HOUKI_HOME` 환경 변수로 변경 가능).

| 파일 | 내용 |
| --- | --- |
| `config.json` | 설정 (처음 실행할 때 기본값으로 생성) |
| `history.jsonl` | 실행한 동작 하나당 한 줄: `time`, `module`, `item`, `action`, `bytes`, `result`, `message` |
| `sizes.jsonl` | `houki scan --sizes`로 기록한 폴더 크기 |

### `config.json`

모든 필드는 생략할 수 있고, 생략하면 기본값을 씁니다. 전체 형식과 기본값은 [README.md의 예시](README.md#configjson)를 참고하세요.

| 필드 | 설명 |
| --- | --- |
| `projectRoots` | 작업 폴더를 찾을 프로젝트 폴더 목록 (기본: 빈 목록) |
| `exclusions.simulators` / `paths` / `runtimes` | 지우지 않을 시뮬레이터 UDID, 폴더 경로, 런타임(`iOS 26.4` 또는 식별자) |
| `modules.<id>.enabled` / `mode` | 모듈 켜기와 모드(`preview` / `confirm` / `auto`, 기본 `preview`) |
| `modules.simulators.staleDays` | 임시 시뮬레이터를 지우기까지의 일수 (기본 1) |
| `modules.simulators.keepers` | 남길 기기 규칙 (역할, 플랫폼, 기기 종류, 기종 이름 패턴, 짝 맺을 역할) |
| `modules.simulators.designatedKeepers` | 새로 만들지 않고 남길 기기로 쓸 기존 시뮬레이터 UDID |
| `modules.worktrees.idleDays` | 작업 폴더를 지우기까지의 유휴 일수 (기본 1) |
| `modules.worktrees.baseBranches` | 기준 브랜치 후보 (기본 `["main", "master"]`) |
| `modules.disk.warnBytes` / `criticalBytes` | 경고·위험 기준 바이트 (기본 100GB / 30GB) |
| `modules.disk.sizeTargets` / `sizeDepth` | 크기를 기록할 폴더와 깊이 (기본: 홈과 프로젝트 폴더, 1단계) |

모드: `preview`(계획만 보여 줌), `confirm`(정리 버튼이나 `houki apply`로 실행), `auto`(검사할 때마다 자동 실행).

## 저장소 구조

```text
Package.swift            HoukiCore 라이브러리 + houki CLI
Sources/HoukiCore/       모듈 프로토콜, 3개 모듈, 명령 실행기, 설정·기록 저장
Sources/houki/           CLI
Tests/HoukiCoreTests/    미리 저장한 명령 출력으로 돌리는 규칙 테스트
App/                     SwiftUI 메뉴바 앱 (XcodeGen용 project.yml)
```

### 모듈 추가하기

`CleanupModule`(`scan`, `plan`, `execute`)을 구현하고 `Houki.builtInModules`에 추가합니다. 실행 직전 재계산, 모드 확인, 기록은 엔진이 처리합니다. 외부 명령은 모두 `CommandRunner`로 실행해야 미리 저장한 출력으로 규칙을 테스트할 수 있습니다.

## 라이선스

[MIT](LICENSE)
