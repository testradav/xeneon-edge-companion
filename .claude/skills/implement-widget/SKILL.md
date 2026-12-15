---
name: implement-widget
description: Implement a new dashboard widget from a description, add it to the fork's all-widgets branch and install the combined app.
argument-hint: <description of the widget>
disable-model-invocation: true
---

# Implement a widget

The widget to build: $ARGUMENTS

If that is empty, ask for a description and stop. Otherwise make sensible choices yourself. Ask only if the widget needs an account, a key or a paid service the user has to supply.

Everything goes to the user's fork, `fork` (`testradav/xeneon-edge-companion`). The widget is built on a branch `<slug>-widget` cut from `all-widgets`, the branch the user runs, then merged into `all-widgets` and installed. Nothing goes to `origin` (`Seol-JY/xeneon-edge-companion`): no PRs there, no ports onto `origin/main`, no pushes.

Invoking this skill is the user's go-ahead to push `<slug>-widget` and `all-widgets` to `fork` and install the combined app. It covers nothing else: no force-pushes, no merging PRs, nothing on `origin`, no other branches. If a step is denied, don't find another route; report it.

## 1. Set up

1. Pick a short kebab-case `<slug>` (`pomodoro`, `air-quality`). If `git grep -n "case <kind>" all-widgets -- Sources` shows the widget already exists, stop and tell the user.
2. From the main checkout, before entering any worktree:
   - `git fetch fork`
   - `git worktree list`: note which worktree has `all-widgets` checked out. If none does, `git worktree add .claude/worktrees/all-widgets all-widgets`.
   - `git worktree add -b <slug>-widget .claude/worktrees/<slug>-widget all-widgets`
3. `EnterWorktree` with the `path` of `<slug>-widget`.

Run git and build commands one at a time from inside the worktree. Compound commands and `git -C` to another worktree are refused there.

## 2. Build it

Read a comparable widget first, and copy its patterns.

- New files: the view in `Sources/EdgeCompanion/Dashboard/<Name>Widget.swift`, any service in its own folder, testable logic in `Sources/EdgeCore`, tests in a new `Tests/EdgeCoreTests/<Name>Tests.swift`, any settings section in `Sources/EdgeCompanion/App/<Name>Section.swift`.
- Register the kind: `WidgetKind` in `App/Settings.swift`, `title` in `App/SettingsView.swift`, `symbol` in `App/LayoutEditor.swift`, `WidgetHost` in `Dashboard/DashboardView.swift`, and an `EmptyView` case in `Dashboard/TelemetryWidgets.swift`. Put each on its own new line, never inside an existing long line, so it merges cleanly with other sessions' widgets.
- Give the kind a `family` and a one-line `summary` in `App/WidgetFamily.swift` (exhaustive switches); they list it under Add widget and make it searchable. Add a new `WidgetFamily` only if none fits. If the widget is the first of a family so far empty, add that family to the lists in both READMEs.
- Add the kind to `WidgetKind.hasOwnSettings` in `Dashboard/WidgetSettingsSide.swift` (an exhaustive switch), and if it has settings, to `WidgetOwnSettings` so they can be edited on the Edge.
- Any widget can be placed several times, each with its own settings. Keep its per-widget settings in `WidgetOptions` (default plus lenient decode), add the kind to `WidgetKind.usesOptions`, pass `slot.options` in `WidgetHost`, and give models that hold state one instance per widget (see `WidgetInstances.swift`). Accounts and tokens stay shared in `AppSettings`. Compare with how `.stocks` does it. If it has settings, its section takes `@Binding var options: WidgetOptions`, next to `StocksSection(options:)` in `App/SettingsView.swift`.
- New `AppSettings` fields need a default and a lenient `v(.field, field)` decode line.
- Colours come from `Theme`: whites and blacks are `Theme.ink.opacity(…)` and `Theme.scrim`, and text on accents `Theme.onAccent`. Inside a `Canvas`, read tokens in `body` first so theme changes redraw it.
- Set `initialSize` (and `minimumSize` if it needs one), and make it look right at every size up to 8 × 2, and upright (2 × 8).
- Every user-facing string goes through `tr("한국어", "English")`.
- Fetch or poll only while the widget is on screen, and back off after failures. Never launch other apps. Keep secrets in the keychain.
- New macOS permissions need the usage text in `scripts/build-app.sh` and, if the hardened runtime needs it, an entitlement in `Resources/EdgeCompanion.entitlements`. Ask for access on a tap, not at launch.
- Update `README.md` and `README.ko.md`: feature, any permission, and what leaves the Mac.

Then:

- `scripts/test.sh` passes.
- `swift build -c release --arch arm64` passes with no new warnings.
- Never launch `.build/.../EdgeCompanion` directly. An unbundled copy seizes touch, writes the default white balance to the panel and can trigger keychain prompts.
- `git diff --stat all-widgets` shows only this widget. No `.claude` files, or personal data such as home paths, emails, tokens or real account data.

Commit, then `git push -u fork <slug>-widget`.

## 3. Add it to all-widgets and install

Other sessions share this branch and the one live app, so take the lock first and hold it until the install is verified:

```
${CLAUDE_SKILL_DIR}/scripts/combined.sh lock <slug>
```

Give that command a 600000 ms timeout; it waits up to 9 minutes. If it stops because another session holds the lock, tell the user who holds it. Never release someone else's lock without the user's word.

1. `EnterWorktree` with the `path` of the `all-widgets` worktree. It must be clean; if it isn't, unlock, and stop and report.
2. `git fetch fork`. If `fork/all-widgets` exists, `git merge --ff-only fork/all-widgets`. If that fails because the branches diverged, unlock, and stop and report.
3. `git merge --no-ff <slug>-widget`. Resolve conflicts by keeping both sides; never drop another widget's lines.
4. `scripts/test.sh` passes.
5. `${CLAUDE_SKILL_DIR}/scripts/combined.sh install <slug>` (600000 ms timeout). It checks that the build contains what is live and every widget the user has placed, backs up the settings, installs, and verifies. If it prints `STOP`, fix the cause or report it. Don't work around a check, and don't call `build-app.sh --install` yourself.
6. `git push fork all-widgets`.
7. `${CLAUDE_SKILL_DIR}/scripts/combined.sh unlock <slug>`. Also unlock if you stop early at any point after taking the lock.

## 4. Report

Give the `all-widgets` commit and build number now live, the test count, how to add the widget (Settings → Dashboard → Widget layout → Add widget…, and its family), any permission prompt to expect, and what hasn't been checked by eye. If a step failed, such as the push, say so and say what is live.
