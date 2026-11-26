# Switchboard for iPhone

Several WhatsApp numbers on one iPhone, outside the WhatsApp app. Each line is the official WhatsApp Web page in its own saved profile. Author: Elias Dan Phiri.

## Install

| Step | Action |
|---|---|
| 1 | Download `Switchboard.ipa` from the latest build run (Actions tab) |
| 2 | Open Sideloadly on the PC, plug in the iPhone, drop in the ipa, sign in with your Apple ID, tick automatic refresh, Start |
| 3 | On the iPhone: Settings, General, VPN & Device Management, trust your Apple ID |
| 4 | On the iPhone: Settings, Privacy & Security, Developer Mode on (iPhone restarts) |

A free Apple ID signs the app for 7 days. Sideloadly's automatic refresh renews it while the PC and iPhone share Wi-Fi. Re-signing keeps your lines; deleting the app loses them.

## Build

| Item | Detail |
|---|---|
| Needs | iOS 17 or later |
| Project | `project.yml` (XcodeGen); the Xcode project is generated |
| Cloud build | `.github/workflows/build.yml` builds an unsigned ipa on every push |

## Layout

| Path | Purpose |
|---|---|
| `Sources/Store.swift` | Lines, unread counts, settings |
| `Sources/LineWebView.swift` | One line: WhatsApp Web in its own profile, downloads, links, prompts |
| `Sources/Views.swift` | Lines list, line screen, add line, settings |
| `Sources/SwitchboardApp.swift` | App start and Face ID lock |
