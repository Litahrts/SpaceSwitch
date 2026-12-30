# SpaceSwitch

SpaceSwitch is a macOS menu bar app that uses **Option + Tab** to switch between individual windows on the current Space. It orders eligible windows by recent focus and shows each window's app icon and title. **Command + Tab** remains the macOS app switcher.

## Controls

| Input | Action |
| --- | --- |
| Option + Tab | Open SpaceSwitch or move to the next window |
| Option + Shift + Tab | Move to the previous window |
| Left / Right Arrow | Move the selection while the switcher is open |
| Hover over an icon | Highlight its window |
| Release Option or press Return | Activate the highlighted window |
| Click an icon | Activate its window |
| Escape | Dismiss the switcher |

## Build

The app targets macOS 13 or later. Building requires Xcode or Command Line Tools with the macOS 26 SDK or newer. The switcher uses native Liquid Glass on macOS 26 and later, with an AppKit material on earlier versions. It respects Reduce Transparency, Increase Contrast, and Differentiate Without Color.

```sh
./Scripts/build.sh
```

The script compiles for the host architecture and creates and verifies an ad hoc signed app at `dist/SpaceSwitch.app`. A build regenerates `dist/`.

## Tests

Run `./Scripts/test.sh` to check window selection and ordering. The tests run with Command Line Tools and use fixtures that do not need Accessibility permission or launch the installed app.

## Install

```sh
./Scripts/install.sh
```

The script builds the app, replaces any installed copy at `~/Applications/SpaceSwitch.app`, and registers a per-user LaunchAgent to open it at login.

Enable SpaceSwitch in **System Settings → Privacy & Security → Accessibility** so it can identify, track, and raise individual windows. macOS may require you to renew that permission after installing a rebuilt app. The SpaceSwitch menu bar item opens the Accessibility pane.

Matching Accessibility windows to their WindowServer IDs uses an undocumented macOS symbol. When that symbol or Accessibility access is unavailable, app-level activation is limited to apps with exactly one normal-layer window across Spaces.

## Project layout

- `Sources/` contains the Swift app, including the switcher view, shortcut handling, window discovery, and recent-window ordering.
- `Info.plist` defines the macOS app bundle.
- `Scripts/` contains the local build and install scripts.
