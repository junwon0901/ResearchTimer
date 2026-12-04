# ResearchTimer ⏱

진짜로 연구한 시간만 세는 macOS 메뉴바 앱. 타이머를 켜고 끄는 게 아니라, 지금 앞에 띄운 앱과 사이트를 1초마다 보고 알아서 셉니다.

## 깐깐한 규칙
- **자리비움 차감**: 키보드·마우스 입력이 2분(설정 가능) 동안 없으면 자리비움으로 보고, 마지막 입력 이후 이미 센 시간까지 되돌려 뺍니다. 영상만 틀어놓거나 창만 띄워 두면 안 셉니다.
- **브라우저는 사이트로 판단**: Chrome·Safari·Arc 등을 켜도 그것만으론 안 셉니다. arXiv, Overleaf, GitHub처럼 연구 사이트로 등록된 곳을 보고 있을 때만 셉니다. 주소를 못 읽으면 안 셉니다.
- **화면 잠금·잠자기·화면 꺼짐** 동안은 멈춥니다.
- **손으로 시간을 더하는 기능은 없습니다.**

## 연구로 세는 것 (기본값, 설정에서 수정)
| 종류 | 앱 | 사이트 |
|---|---|---|
| 코딩·실험 | VS Code, Cursor, Xcode, 터미널, iTerm2, Warp, Ghostty, PyCharm, Zed | github.com, huggingface.co, colab, wandb.ai, pytorch.org, ros.org … |
| 논문 읽기 | 미리보기, Skim, PDF Expert, Zotero, Acrobat | arxiv.org, Google Scholar, openreview.net, IEEE, ACM, DBpia, RISS, 브라우저로 연 PDF 파일 … |
| 논문 쓰기 | Word, PowerPoint, Pages, Keynote, Notion, Obsidian | overleaf.com, docs.google.com, notion.so |
| AI 도구 | Claude, ChatGPT | claude.ai, chatgpt.com, gemini.google.com, perplexity.ai |

학교 서버에 SSH로 접속해 일하는 시간은 터미널 시간으로 들어갑니다.

## 화면
메뉴바에 `⏱ 3:42 | 52h`처럼 **오늘 연구시간 | 이번 주 누적**이 뜨고, 연구 중이 아니면 흐려집니다. 누르면:
- **이번 주 목표**: 기본 목표 100시간, 최소 80시간 (월요일 시작, 설정에서 변경). 진행 막대에 최소 목표 눈금이 있고 최소를 넘기면 초록색
- 남은 날 동안 하루 몇 시간씩 해야 목표·최소 목표에 닿는지
- 지금 상태 (측정 중 / 연구 아님 / 자리비움 / 멈춤), 오늘 타임라인
- 종류별 시간, 연구한 곳 순위
- **연구로 안 센 시간** 목록과 `+` 버튼: 빠진 앱·사이트를 바로 연구로 추가 (지난 기록에도 바로 반영)
- 이번 주 월~일 막대그래프 (점선은 하루 목표 페이스, 100시간이면 하루 14.3시간), CSV 내보내기

## 빌드와 설치
Xcode나 Command Line Tools(`xcode-select --install`)가 필요하고, macOS 13 이상에서 돌아갑니다.

```bash
./build.sh
```

`/Applications/ResearchTimer.app`에 설치하고 실행합니다. 설정에서 **로그인할 때 자동으로 실행**을 켜 두세요.

## 권한
- **자동화 (브라우저)**: 브라우저를 처음 앞에 띄우면 "ResearchTimer가 Google Chrome을 제어하려고 합니다"라고 물어봅니다. 허용해야 사이트를 판단할 수 있어요. 도메인만 저장하고 전체 주소는 저장하지 않습니다.
- 다른 권한(손쉬운 사용, 화면 기록, 입력 모니터링)은 필요 없습니다.
- 직접 빌드한 앱은 다시 빌드할 때마다 서명이 바뀌어서 자동화 권한을 또 물어볼 수 있습니다.
- Firefox는 주소를 읽을 방법이 없어 연구로 세지 않습니다.

## 기록
`~/Library/Application Support/ResearchTimer/`
- `days/YYYY-MM-DD.json`: 날짜별 기록 (앱, 도메인, 시작·끝 시각)
- `rules.json`: 연구 앱·사이트 규칙

분류는 저장하지 않고 볼 때마다 현재 규칙으로 계산하므로, 규칙을 바꾸면 지난 기록 집계도 같이 바뀝니다. 기록은 이 Mac 밖으로 나가지 않습니다.
