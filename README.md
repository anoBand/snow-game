# 눈 치우는 게임

군대 제설을 소재로 한 1인칭 로우폴리 3D 증분 게임 (Godot 4.7, GDScript, Compatibility 렌더러).
기획은 [`docs/design.md`](docs/design.md).

## 해 보기 (Godot 웹 에디터)

1. GitHub에서 브랜치를 고르고 **Code → Download ZIP**.
2. https://editor.godotengine.org 에서 에디터 실행(버전 4.7.x) → 프로젝트 매니저 **가져오기(Import)** → 받은 ZIP 선택.
3. 프로젝트가 열리면(처음에는 가져오기에 잠깐 걸림) 오른쪽 위 **실행(F5)**.
   새 커밋을 해 보려면 ZIP을 다시 받아 가져온다.

## 개발

| 할 일 | 명령 |
|---|---|
| 단위 테스트 | `tools/test.sh` |
| 웹 빌드 (`build/web/`) | `tools/build-web.sh` (글꼴에 없는 글자가 있으면 멈춤) |
| 브라우저 확인 | `tests/e2e/run.mjs` (헤드리스 Chromium, 스크린샷) |

- Godot 경로는 `GODOT` 환경 변수로 바꿀 수 있다(기본 `~/tools/godot/4.7.2/...`).
- 장면·지형·모델은 코드로 만든다(`scripts/world_builder.gd`, `scripts/snow_field.gd`). 에디터 없이도 고칠 수 있게.
- 수치는 `data/balance.json`에 모았다. 고친 뒤 다시 빌드하면 반영된다.
- 글꼴: Noto Sans KR(OFL, `assets/fonts/OFL.txt`)을 KS X 1001 한글 2,350자 + ASCII로 줄인 것. 새 글자가 필요하면 `chars.txt`를 늘려 다시 만든다.
- 개발용 주소 옵션: `?autostart`(메뉴 건너뛰기), `?demo`(자동으로 담기·버리기), `?storm`(곧바로 폭설), `?shop`(상점 창), `?talk`(보급관 앞).

## 조작

WASD 이동 · 마우스 시점 · 클릭: 눈 담기 / 도로 양 끝 너머(건물 양옆)를 보고 클릭: 버리기 · 생활관 앞 보급관을 보고 클릭: 보급(상점) · Esc: 일시정지(설정), 다시 Esc: 계속
