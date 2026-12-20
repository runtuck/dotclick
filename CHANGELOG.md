# Changelog

## 1.1.3

- Updates never install by accident. Check for Updates no longer takes focus from the app you are using, Return never presses **Update** (in the window or the confirmation, where **Cancel** is now the default), confirming installs exactly the version shown, and **Update** stays disabled for a second after it appears, so keys or clicks meant for another app can't land on it.
- After an update, the Accessibility notice only appears if the permission is really off (it looks twice, a few seconds apart), and it is now a line in the panel instead of a dialog. With the release certificate from 1.1.2 it stays on, so you normally won't see it.
- About no longer pulls focus, and the README's install steps name the current zip instead of 1.0.0.

## 1.1.2

- Updates keep the Accessibility permission. Dotclick is now signed with its own lasting certificate instead of a new ad-hoc signature for every build, so macOS remembers the permission across updates. Switch Accessibility on once more after installing 1.1.2; later updates keep it.
- Safer updates: Dotclick only installs updates signed with that same certificate, and refuses anything else.

## 1.1.1

- Nothing of Dotclick's shows over full-screen apps anymore. The panel and dots hide while another app is full screen and come back when you leave it, and the Updates window, About and alerts open on your normal desktop. Clicking still works inside a full-screen app.
- New option at the bottom of the panel: **Show panel and dots over full-screen apps** (off by default), for clicking inside full-screen games.
- First launch no longer asks for Accessibility. The panel opens ready to use (Cursor, 100 ms, 3 s delay); Dotclick asks the first time you press Start, with one line on why and a button that opens the right Settings page.
- SF Symbols on Start/Stop, Add/Remove Dot and the update buttons, and one accent color, the dot red, for the key actions.
- The panel now always has a **Check for Updates…** button, so you can update without the menu bar. It turns into **Update available: X** when there is one.

## 1.1.0

- Updates, like Desk Deck: Dotclick checks GitHub for a new version once a day (switch it off in Dotclick > Check for Updates…) and shows **Update Available** in the menu and the panel. **Update to X…** downloads the release, checks its checksum, bundle id, version and signature, replaces Dotclick and restarts. Nothing installs without your click.
- After an update, Dotclick explains how to switch Accessibility on again (macOS resets it for every new version of an app without a paid developer certificate).
- The only network request Dotclick makes is this update check.

## 1.0.0

First public release.

- Click where your cursor is, or on numbered dots you place anywhere on screen.
- Interval and start delay in hours, minutes, seconds and milliseconds. Stop after a set number of clicks, or run until stopped.
- Left, right or double click.
- Keep cursor free: dots are clicked without moving your mouse.
- Interval per dot: every dot on its own timer.
- Stop any time with Control+Option+S, the Stop button, closing the panel, or by moving the mouse into the top-left corner of a screen.
- Clear errors for numbers it cannot use, instead of guessing.
- Dots that end up off screen (for example after unplugging a display) come back onto a visible screen.
- Optional, off by default: Chrome page clicks (advanced). See the README for what it needs and the risk.
- No network access, no accounts, no tracking.
