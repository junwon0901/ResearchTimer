# ResearchTimer ⏱

A macOS menu bar app that counts only the time you actually spend on research. There is no start/stop button: every second it looks at the app (and, in a browser, the website) in front of you and decides for itself.

## Install
No build needed.

1. Download `ResearchTimer.zip` from [Releases](https://github.com/junwon0901/ResearchTimer/releases/latest) (sign in to GitHub first; the repository is private).
2. In Terminal:

```bash
ditto -x -k ~/Downloads/ResearchTimer.zip /Applications && xattr -dr com.apple.quarantine /Applications/ResearchTimer.app && open /Applications/ResearchTimer.app
```

The app is not notarized, so the `xattr` step is what lets macOS open it. With a clone of this repository, `./install.sh ~/Downloads/ResearchTimer.zip` does the same and also quits a running copy first; with the GitHub CLI signed in, `./install.sh` alone downloads the latest release.

Requires macOS 13 or later on Apple silicon. Judging AI chats by topic needs macOS 26 with Apple Intelligence turned on.

Turn on **Open at login** in Settings so it is always measuring.

## Measurement rules
- **Away time is subtracted.** If there is no keyboard or mouse input for 2 minutes (configurable), you are treated as away, and the time since your last input is taken back too. Leaving a window open or a video playing does not count.
- **Browsers are judged by website.** Having Safari open is not enough; only sites on the research list (arXiv, Overleaf, GitHub, …) count. If the address can't be read, the time is not counted.
- **Paused** while the screen is locked, the Mac is asleep or the display is off.
- **No manual time entry.**

## AI chats
Claude, ChatGPT and the other AI tools are used for research and for everything else, so time in them is judged per conversation:
1. The conversation title is read: from the Safari tab title on claude.ai or chatgpt.com, or from the app window via Accessibility for the Claude and ChatGPT apps (macOS asks for Accessibility permission once).
2. Your own correction for that conversation wins. Correct one from the popover with `+` / `−`.
3. Titles containing an excluded word (games, movies, shopping, … editable) are never research.
4. Otherwise Apple's on-device model decides from the title and a short description of your research (editable in Settings). It runs locally, costs nothing, and is asked once per new conversation; the answer is cached in `verdicts.json`.
5. Until a conversation is judged, or when its title can't be read, its time does not count. When the on-device model is unavailable, titled conversations without an excluded word count.

Building personal tools (including this app) is not research.

## What counts as research (defaults, editable in Settings)
| Type | Apps | Websites |
|---|---|---|
| Coding & experiments | VS Code, Cursor, Xcode, Terminal, iTerm2, Warp, Ghostty, PyCharm, Zed | github.com, huggingface.co, Colab, wandb.ai, pytorch.org, ros.org … |
| Reading papers | Preview, Skim, PDF Expert, Zotero, Acrobat | arxiv.org, Google Scholar, openreview.net, IEEE, ACM, DBpia, RISS, PDF files opened in a browser … |
| Writing | Word, PowerPoint, Pages, Keynote, Notion, Obsidian | overleaf.com, docs.google.com, notion.so |
| AI tools (judged per conversation) | Claude, ChatGPT | claude.ai, chatgpt.com, gemini.google.com, perplexity.ai |

Time spent in an SSH session to a lab server counts as terminal time.

Supported browsers: Safari (and Safari Technology Preview), plus Chrome, Arc, Edge, Brave, Whale, Vivaldi and Opera. Firefox can't report its address, so Firefox time is not counted.

## What you see
The menu bar shows **today | this week**, e.g. `⏱ 3:42 | 52h`, dimmed when you are not researching. Click it for:
- **Weekly goal**: 100 hours target, 80 hours minimum by default (weeks start on Monday; change in Settings). The bar has a tick at the minimum and turns green once you pass it
- How many hours a day you need for the rest of the week to reach the target and the minimum
- Current state (measuring / not research / away / paused) and today's timeline
- Time per type and the top apps and sites you researched in
- **Not counted** list with a `+` button to add a missing app or site as research (past logs update immediately)
- Monday–Sunday bar chart with a dashed daily pace line (100 h/week = 14.3 h/day), CSV export

## Permissions
- **Automation (Safari)**: the first time Safari is in front, macOS asks whether ResearchTimer may control Safari. Allow it so websites can be checked. If you declined, enable it in System Settings › Privacy & Security › Automation. Only the domain is stored, never the full URL.
- **Accessibility**: only to read the conversation title of the Claude and ChatGPT apps' windows. Without it, chats in those apps do not count.
- No Screen Recording or Input Monitoring permission is needed.

## Data
`~/Library/Application Support/ResearchTimer/`
- `days/YYYY-MM-DD.json`: per-day log (app, domain, start and end time)
- `rules.json`: research apps and websites, excluded words, per-conversation corrections
- `verdicts.json`: on-device model answers per conversation title

Categories are not stored; they are computed from the current rules whenever you look, so editing the rules also updates past totals. Nothing leaves your Mac.

## Build from source
Requires Xcode or the Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

Building with the macOS 26 SDK includes the on-device model; older SDKs build without it. Every push to `main` is built on a macOS 26 runner by GitHub Actions; bump `VERSION` to publish a new release.
