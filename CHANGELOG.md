# Changelog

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
