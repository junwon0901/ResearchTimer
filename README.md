# ResearchTimer ⏱

A macOS menu bar app that counts only the time you actually spend on research. There is no start/stop button: every second it looks at the app (and, in a browser, the website) in front of you and decides for itself.

## Install
No build needed. Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/junwon0901/ResearchTimer/main/install.sh | bash
```

It downloads the latest release, installs it into `/Applications/ResearchTimer.app` and launches it. Run the same command again to update.

Requires macOS 13 or later on Apple silicon. Judging AI chats by topic needs macOS 26 with Apple Intelligence turned on.

Turn on **Open at login** in Settings so it is always measuring.

## Measurement rules
- **Away time is subtracted.** If there is no keyboard or mouse input for 2 minutes (configurable), you are treated as away, and the whole gap since your last input does not count. Leaving a window open or a video playing does not count.
- **Browsers are judged by website.** Having Safari open is not enough; only sites on the research list (arXiv, Overleaf, GitHub, …) count. If the address can't be read, the time is not counted.
- **Paused** while the screen is locked, the Mac is asleep or the display is off.
- **No manual time entry.**

## AI chats
Claude, ChatGPT and the other AI tools are used for research and for everything else, so time in them is judged per conversation:
1. The conversation title is read, cheapest source first:
   - Safari (and other supported browsers): the tab title on claude.ai, chatgpt.com, …
   - Claude / ChatGPT apps: the window title (the ChatGPT app shows the current chat there).
   - If the window title says nothing (e.g. just "Claude"), the top strip of the window, where the app shows the project and chat name. Every 5 seconds a tiny 64×6 thumbnail of that strip is compared with the last one; the text is read (on-device, Vision) only when the strip changed and was never seen before, e.g. after switching chats or projects. The captured picture stays in memory and is dropped right after; it is never saved or sent.
2. Your own correction for that conversation wins. Correct one from the popover with `+` / `−`.
3. Titles containing an excluded word (games, movies, shopping, … editable) are never research.
4. Otherwise Apple's on-device model decides from the title and a short description of your research (editable in Settings). It runs locally, costs nothing, and is asked once per new conversation; the answer is cached in `verdicts.json`.
5. Until a conversation is judged, or when its title can't be read, its time does not count. When the on-device model is unavailable, titled conversations without an excluded word count.

Every header read and every model judgment is logged as one JSON line in `reads.log` (time, app, reason, characters read, milliseconds, verdict; no text). The popover and Settings show today's counts, and Settings has a button to open the log.

Building personal tools (including this app) is not research.

## How data is kept (borrowed from ActivityWatch)
Like [ActivityWatch](https://github.com/ActivityWatch/activitywatch), the app keeps two raw logs per day and only combines them when it shows totals:
- **What was in front**: app, site and (for research apps and sites) window or page title, recorded every second, also while you are away.
- **Input gaps**: every stretch of a minute or more without keyboard or mouse input.

Research time = time in research apps and sites − gaps at least as long as the away threshold. Nothing is cut out of the log itself, so changing the threshold or the rules recalculates past days too.

**Title rules** work the same way as ActivityWatch's category rules: a research app's window title (e.g. VS Code shows the project) or a research site's page title that contains an excluded word does not count. `ResearchTimer` is excluded by default, since building this app is not research; add your other side projects in Settings.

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
- **Weekly goal**: 80 hours by default (weeks start on Monday; change in Settings). The bar turns green once you reach it
- How many hours a day you need for the rest of the week; the week you start using the app is partial and is not counted toward the goal
- Current state (measuring / not research / away / paused) and today's timeline
- Time per type and the top apps and sites you researched in
- **Not counted** list with a `+` button to add a missing app or site as research (past logs update immediately)
- Monday–Sunday bar chart with a dashed daily pace line (80 h/week = 11.4 h/day), CSV export

## Permissions
- **Automation (Safari)**: the first time Safari is in front, macOS asks whether ResearchTimer may control Safari. Allow it so websites can be checked. If you declined, enable it in System Settings › Privacy & Security › Automation. Only the domain is stored, never the full URL.
- **Screen Recording**: to read the Claude and ChatGPT apps' window titles and, when those say nothing, their header strip. Without it, chats in those apps do not count. macOS applies the permission after the app restarts.
- No Accessibility or Input Monitoring permission is needed.
- The installer signs the app with a certificate it creates once in your login keychain ("ResearchTimer Local Signing"), so permissions survive updates. The first time, macOS may ask to let `codesign` use that key; choose **Always Allow**.

## Data
`~/Library/Application Support/ResearchTimer/`
- `days/YYYY-MM-DD.json`: per-day log: segments (app, domain, title, start, end) and input gaps
- `rules.json`: research apps and websites, excluded words, per-conversation corrections
- `verdicts.json`: on-device model answers per conversation title
- `reads.log`: one line per header read or model judgment

Categories are not stored; they are computed from the current rules whenever you look, so editing the rules also updates past totals. Nothing leaves your Mac.

## Build from source
Requires Xcode or the Command Line Tools (`xcode-select --install`).

```bash
./build.sh
```

Building with the macOS 26 SDK includes the on-device model; older SDKs build without it. Every push to `main` is built on a macOS 26 runner by GitHub Actions; bump `VERSION` to publish a new release.
