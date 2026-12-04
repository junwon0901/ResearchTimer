# ResearchTimer ⏱

A macOS menu bar app that counts only the time you actually spend on research. There is no start/stop button: every second it looks at the app (and, in a browser, the website) in front of you and decides for itself.

## Install
No build needed. Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/junwon0901/ResearchTimer/main/install.sh | bash
```

It downloads the latest release, installs it into `/Applications/ResearchTimer.app` and launches it. Run the same command again to update. Requires macOS 13 or later (Apple silicon and Intel).

You can also download `ResearchTimer.zip` from [Releases](https://github.com/junwon0901/ResearchTimer/releases/latest). The app is not notarized, so on first launch right-click it and choose **Open**.

Turn on **Open at login** in Settings so it is always measuring.

## Measurement rules
- **Away time is subtracted.** If there is no keyboard or mouse input for 2 minutes (configurable), you are treated as away, and the time since your last input is taken back too. Leaving a window open or a video playing does not count.
- **Browsers are judged by website.** Having Safari open is not enough; only sites on the research list (arXiv, Overleaf, GitHub, …) count. If the address can't be read, the time is not counted.
- **Paused** while the screen is locked, the Mac is asleep or the display is off.
- **No manual time entry.**

## What counts as research (defaults, editable in Settings)
| Type | Apps | Websites |
|---|---|---|
| Coding & experiments | VS Code, Cursor, Xcode, Terminal, iTerm2, Warp, Ghostty, PyCharm, Zed | github.com, huggingface.co, Colab, wandb.ai, pytorch.org, ros.org … |
| Reading papers | Preview, Skim, PDF Expert, Zotero, Acrobat | arxiv.org, Google Scholar, openreview.net, IEEE, ACM, DBpia, RISS, PDF files opened in a browser … |
| Writing | Word, PowerPoint, Pages, Keynote, Notion, Obsidian | overleaf.com, docs.google.com, notion.so |
| AI tools | Claude, ChatGPT | claude.ai, chatgpt.com, gemini.google.com, perplexity.ai |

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
- No Accessibility, Screen Recording or Input Monitoring permission is needed.

## Data
`~/Library/Application Support/ResearchTimer/`
- `days/YYYY-MM-DD.json`: per-day log (app, domain, start and end time)
- `rules.json`: research apps and websites

Categories are not stored; they are computed from the current rules whenever you look, so editing the rules also updates past totals. Nothing leaves your Mac.

## Build from source
Requires Xcode or the Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

Every push to `main` is built on macOS by GitHub Actions. Bump `VERSION` to publish a new release, which `install.sh` then picks up.
