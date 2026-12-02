---
name: implement-widget
description: Implement a new dashboard widget from a description, add it to the fork's all-widgets branch, install the combined app, and open a PR for that one widget on the origin repo.
argument-hint: <description of the widget>
disable-model-invocation: true
---

# Implement a widget

The widget to build: $ARGUMENTS

If that is empty, ask for a description and stop. Otherwise make sensible choices yourself. Ask only if the widget needs an account, a key or a paid service the user has to supply.

The result is the same widget in two places:

| | Branch | Based on | Goes to |
|---|---|---|---|
| Origin PR | `pr/<slug>-widget` | `origin/main` | PR on `Seol-JY/xeneon-edge-companion`, this widget only |
| The user's app | `all-widgets` | everything the user runs | `fork` (`testradav/xeneon-edge-companion`), and the installed app |

The user runs `all-widgets` whether or not origin merges anything. Origin's `main` lacks the fork's 8 × 2 grid, themes and other widgets, so the PR must not depend on them.

Invoking this skill is the user's go-ahead to push `pr/<slug>-widget` and `all-widgets` to `fork`, open the one PR on origin, and install the combined app. It covers nothing else: no force-pushes, no merging PRs, no pushes to `origin`, no other branches. If a step is denied, don't find another route; report it.

## 1. Set up

1. Pick a short kebab-case `<slug>` (`pomodoro`, `air-quality`). If `git grep -n "case <kind>" all-widgets -- Sources` or an open PR (`gh pr list -R Seol-JY/xeneon-edge-companion`) shows the widget already exists, stop and tell the user.
2. From the main checkout, before entering any worktree:
   - `git fetch origin` and `git fetch fork`
   - `git worktree add --no-track -b pr/<slug>-widget .claude/worktrees/pr-<slug>-widget origin/main`
   - `git worktree list`: note which worktree has `all-widgets` checked out. If none does, `git worktree add .claude/worktrees/all-widgets all-widgets`.
3. `EnterWorktree` with the `path` of `pr-<slug>-widget`.

Run git and build commands one at a time from inside the worktree. Compound commands and `git -C` to another worktree are refused there.

## 2. Build it on origin's code

Read a comparable widget first. Copy the patterns in this worktree, not from `all-widgets`.

- New files: the view in `Sources/EdgeCompanion/Dashboard/<Name>Widget.swift`, any service in its own folder, testable logic in `Sources/EdgeCore`, tests in a new `Tests/EdgeCoreTests/<Name>Tests.swift`, any settings section in `Sources/EdgeCompanion/App/<Name>Section.swift`.
- Register the kind: `WidgetKind` in `App/Settings.swift`, `title` in `App/SettingsView.swift`, `symbol` in `App/LayoutEditor.swift`, `WidgetHost` in `Dashboard/DashboardView.swift`, and an `EmptyView` case in `Dashboard/TelemetryWidgets.swift`. Put each on its own new line, never inside an existing long line, so `all-widgets` merges cleanly.
- New `AppSettings` fields need a default and a lenient `v(.field, field)` decode line.
- Use only `Theme` tokens that exist on origin. Compare sizes with `==` instead of an exhaustive `switch`: `WidgetSize` is an enum on origin and a struct on `all-widgets`. Handle 1×1, 2×1, 1×2 and 2×2.
- Every user-facing string goes through `tr("한국어", "English")`.
- Fetch or poll only while the widget is on screen, and back off after failures. Never launch other apps. Keep secrets in the keychain.
- New macOS permissions need the usage text in `scripts/build-app.sh` and, if the hardened runtime needs it, an entitlement in `Resources/EdgeCompanion.entitlements`. Ask for access on a tap, not at launch.
- Update `README.md` and `README.ko.md`: feature, any permission, and what leaves the Mac.

Then:

- `scripts/test.sh` passes.
- `swift build -c release --arch arm64` passes with no new warnings.
- Never launch `.build/.../EdgeCompanion` directly. An unbundled copy seizes touch, writes the default white balance to the panel and can trigger keychain prompts.
- `git diff --stat origin/main` shows only this widget. No fork features, `.claude` files, or personal data such as home paths, emails, tokens or real account data.

Commit, then `git push -u fork pr/<slug>-widget`.

## 3. Add it to all-widgets and install

Other sessions share this branch and the one live app, so take the lock first and hold it until the install is verified:

```
${CLAUDE_SKILL_DIR}/scripts/combined.sh lock <slug>
```

Give that command a 600000 ms timeout; it waits up to 9 minutes. If it stops because another session holds the lock, tell the user who holds it. Never release someone else's lock without the user's word.

1. `EnterWorktree` with the `path` of the `all-widgets` worktree. It must be clean; if it isn't, unlock, and stop and report.
2. `git fetch fork`. If `fork/all-widgets` exists, `git merge --ff-only fork/all-widgets`. If that fails because the branches diverged, unlock, and stop and report.
3. `git merge --no-ff pr/<slug>-widget`. Resolve conflicts by keeping both sides; never drop another widget's lines.
4. Adapt the widget to the fork in a separate commit, only where needed:
   - whites and blacks become `Theme.ink.opacity(…)` and `Theme.scrim`, and text on accents `Theme.onAccent`
   - inside a `Canvas`, read tokens in `body` first so theme changes redraw it
   - any widget can be placed several times, each with its own settings. Move the widget's `AppSettings` fields into `WidgetOptions` (default plus lenient decode), add the kind to `WidgetKind.usesOptions`, pass `slot.options` in `WidgetHost`, and give models that hold state one instance per widget (see `WidgetInstances.swift`). Accounts and tokens stay shared. Compare with how `.stocks` does it
   - if it has settings, its section takes `@Binding var options: WidgetOptions`, next to `StocksSection(options:)` in `App/SettingsView.swift`
   - add the kind to `WidgetKind.hasOwnSettings` in `Dashboard/WidgetSettingsSide.swift` (an exhaustive switch), and if it has settings, to `WidgetOwnSettings` so they can be edited on the Edge
   - give the kind a `family` and a one-line `summary` in `App/WidgetFamily.swift` (exhaustive switches); they list it under Add widget and make it searchable. Add a new `WidgetFamily` only if none fits. If the widget is the first of a family so far empty (News, Home), add that family to the lists in both READMEs
   - set `initialSize` (and `minimumSize` if it needs one), and make it look right at sizes up to 8 × 2
5. `scripts/test.sh` passes.
6. `${CLAUDE_SKILL_DIR}/scripts/combined.sh install <slug>` (600000 ms timeout). It checks that the build contains what is live and every widget the user has placed, backs up the settings, installs, and verifies. If it prints `STOP`, fix the cause or report it. Don't work around a check, and don't call `build-app.sh --install` yourself.
7. `git push fork all-widgets`.
8. `${CLAUDE_SKILL_DIR}/scripts/combined.sh unlock <slug>`. Also unlock if you stop early at any point after taking the lock.

## 4. Open the origin PR

Write the body to a temporary file and run:

```
gh pr create -R Seol-JY/xeneon-edge-companion --base main --head testradav:pr/<slug>-widget --title "Add <name> widget" --body-file <file>
```

Write the body in English with these sections: **What**, **How it works**, **Sizes and states**, **Permission** (and what data leaves the Mac), **Testing**. Under Testing, say what you ran on `pr/<slug>-widget` itself, and list plainly what nobody has seen working yet. Don't mention the fork's other widgets, grid or themes. Add the session's PR attribution line.

Then check it: `gh pr view <number> -R Seol-JY/xeneon-edge-companion --json files,mergeable`. It must list only this widget's files.

## 5. Report

Give the PR link, the `all-widgets` commit and build number now live, the test counts for both branches, how to add the widget (Settings → Dashboard → Widget layout → Add widget…, and its family), any permission prompt to expect, and what hasn't been checked by eye. If one half failed, such as the PR, say so and say what is live.
