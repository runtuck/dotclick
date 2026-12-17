# Dotclick

A free auto clicker for Mac. Click where your cursor is, or drop numbered dots anywhere on screen and let Dotclick click them for you, at the pace you set.

<p align="center"><img src="docs/screenshot.png" width="297" alt="The Dotclick panel in Dots mode, with interval, delay, clicks, type and target settings"></p>

- **Cursor mode:** clicks wherever the mouse is.
- **Dots mode:** clicks numbered dots in order (1, 2, 3, then repeat). Drag the dots where you want them; they stay put between launches.
- **Keep cursor free:** dots are clicked without moving your mouse, so you can keep working.
- **Interval per dot:** give every dot its own timer.
- **Interval and delay** in hours, minutes, seconds and milliseconds. **Clicks** stops after a set number (0 means until you stop it).
- **Left, right or double click.**
- **Stops when you need it to:** Control+Option+S from any app, the Stop button, closing the panel, or the failsafe corner (below).
- Small, native, and private: no network access, no account, no tracking.

Requires macOS 13 Ventura or later. Runs natively on Apple silicon and Intel.

## Install

1. Download `Dotclick-1.0.0.zip` from the [latest release](https://github.com/runtuck/dotclick/releases/latest).
2. Double-click the zip, then drag **Dotclick** into your **Applications** folder.
3. Open it. The first time, macOS blocks it, because Dotclick is free and not signed with a paid Apple developer certificate. To open it anyway:
   1. Click **Done** (not Move to Trash) on the warning.
   2. Open **System Settings > Privacy & Security**.
   3. Scroll down to the message about Dotclick and click **Open Anyway**, then enter your password.
   4. Click **Open Anyway** once more in the dialog that appears.

   You only do this once.
4. Give Dotclick permission to click: **System Settings > Privacy & Security > Accessibility**, turn on **Dotclick**. macOS asks for this the first time you open it. There is no need to relaunch; the panel says **Ready** once access is granted.

Want to check the download? Each release has a `.sha256` file next to the zip:

```sh
shasum -a 256 -c Dotclick-1.0.0.zip.sha256
```

## Use it

1. Set the **Interval** (time between clicks) and **Delay** (countdown before the first click).
2. Set **Clicks** to stop after that many, or leave it at 0 to run until you stop it.
3. Pick a **Type**: Left, Right or Double.
4. Pick a **Target**:
   - **Cursor:** point the mouse where you want the clicks.
   - **Dots:** click **Add Dot** and drag each dot over what you want clicked. The crosshair in the middle is exactly where the click lands.
5. Press **Start** or Control+Option+S.

Clicks never land on the Dotclick panel itself, so Stop is always within reach. The shortest interval is 10 ms.

### Stopping

Any of these stops clicking straight away:

- **Control+Option+S**, from any app.
- The **Stop** button.
- **Closing the panel.** Click the Dock icon, or **Window > Show Panel**, to bring it back.
- **The failsafe corner:** move the mouse into the **top-left corner** of any screen.

If another app already uses Control+Option+S, the panel tells you and the Start button still works. Pressing Control+Option+S while the panel is closed or Dotclick is hidden brings the panel back before it starts, so clicking never runs out of sight; hiding Dotclick (Command+H) stops a run.

### Keep cursor free

With **Keep cursor free** on (Dots mode), your mouse never moves. For each dot, Dotclick first tries to press the button or control under it through macOS Accessibility. If there is nothing pressable there, it sends the click straight to the app that owns that window. Double clicks always use the second way, because pressing a control twice is not the same as double-clicking it.

Buttons, checkboxes and most standard controls work this way. Some apps, and custom-drawn areas such as games or canvases, ignore clicks that arrive without the cursor. If a dot does nothing, turn **Keep cursor free** off: the cursor then jumps to the dot, clicks, and jumps back in an instant.

For Chrome, Edge, Brave and apps built on Electron, Dotclick sets a standard Accessibility flag (`AXManualAccessibility`) so their web content can be pressed. It is only set on those apps, when a run starts with a dot over them. It stays on until that app quits, which can make it use a little more CPU; quitting and reopening the app turns it off.

### Chrome page clicks (advanced, off by default)

Some web pages ignore Accessibility presses. **Chrome page clicks** asks Chrome itself to click the element under the dot, using JavaScript sent through Apple Events. It appears under **Keep cursor free** in Dots mode and is **off by default**.

> **Think before you turn this on.** It only works if you enable **View > Developer > Allow JavaScript from Apple Events** in Chrome. That Chrome setting lets *any* app you have allowed to control Chrome (System Settings > Privacy & Security > Automation) run JavaScript in *every* tab you have open, including your email and bank. Dotclick only ever sends a fixed click script, but the setting applies to all apps, not just Dotclick.

If you use it:

1. In Chrome: **View > Developer > Allow JavaScript from Apple Events**.
2. Turn on **Chrome page clicks (advanced)** in Dotclick and press Start. macOS asks whether Dotclick may control Chrome; click **Allow**.

When you are done, turn it back off in Chrome: **View > Developer > Allow JavaScript from Apple Events** again, so the check mark goes away. You can also remove Dotclick under **System Settings > Privacy & Security > Automation**.

Clicks made by a script are marked as untrusted by the browser (`isTrusted` is false), so some sites ignore them anyway. Edge and Brave work the same way.

## Privacy

Dotclick is private by design.

- It runs entirely on your Mac. It contains no networking code and never connects to the internet.
- No account, no analytics, no telemetry, no crash reporting.
- Its only saved data is your settings and dot positions, in the standard macOS preferences file for `io.github.runtuck.dotclick`.
- It asks for exactly one permission, Accessibility, which macOS requires for any app that clicks for you. Automation (control of Chrome) is only requested if you turn on Chrome page clicks.

## Uninstall

1. Quit Dotclick (Command+Q).
2. Drag **Dotclick** from Applications to the Trash.
3. Remove its settings:

   ```sh
   defaults delete io.github.runtuck.dotclick
   ```

4. In **System Settings > Privacy & Security > Accessibility**, select Dotclick and click the minus button. Do the same under **Automation** if you used Chrome page clicks.

## Build from source

You need Xcode or the Xcode Command Line Tools (Swift 5.9 or later).

```sh
git clone https://github.com/runtuck/dotclick.git
cd dotclick
swift test          # unit tests
./build.sh          # builds build/Dotclick.app
./build.sh --install  # builds and copies it to /Applications
```

`build.sh` signs ad-hoc, like the release. macOS ties the Accessibility permission to the exact build, so after a rebuild you may need to switch Dotclick off and on again in the Accessibility list. To avoid that while developing, make a self-signed code signing certificate in Keychain Access and build with `DOTCLICK_SIGN_IDENTITY="Your Certificate Name" ./build.sh`.

Releases are built by GitHub Actions ([`.github/workflows/release.yml`](.github/workflows/release.yml)) when a version tag is pushed: tests, universal build, ad-hoc signing, zip and checksum.

Layout:

- `Sources/DotclickCore`: input parsing, screen math, failsafe and the Chrome script builder. Pure Swift, unit tested.
- `Sources/Dotclick`: the app (AppKit).
- `Tests/DotclickCoreTests`: unit tests.
- `scripts/make_icon.swift`: draws the app icon.

## License

[MIT](LICENSE). Free to use, change and share.

Dotclick is an independent project. Chrome is a trademark of Google LLC; Edge of Microsoft; Brave of Brave Software. Dotclick is not affiliated with any of them.
