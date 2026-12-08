# Switchboard for iPhone

One iPhone app for several WhatsApp lines, Telegram, WeChat, Messenger, Instagram, X, LinkedIn, Facebook, Gmail, Outlook and any other site. Each channel is the service's own web page, running in its own sealed profile on the phone, so two accounts of the same service never share a sign-in.

Switchboard has no server. Nothing is sent anywhere by the app itself: every message goes straight from the service's page to the service.

Author: Elias Dan Phiri.

## Why it exists

Running more than one business line from one phone usually means several phones, or logging in and out all day. Switchboard keeps every line signed in side by side, shows who is waiting for a reply across all of them, and adds the small tools a busy inbox needs: quick replies, follow-up reminders, notes on a contact, and carrying text from one channel to another.

## What is in it

| Area | Contents |
|---|---|
| Ops deck | Unread count for each channel, who is waiting on a reply, one feed across the WhatsApp lines, command bar |
| Channel screen | The service's page, plus Replies, Remind, Note, Relay and Translate |
| Follow-ups | Alerts on the phone at a set time, with an optional message ready to insert |
| Message alerts | An iOS alert for a new message on any line, with the app open or in the background; unread badge on the icon; a tone for each line; quiet hours |
| Network | WhatsApp lines, social and mail channels, focus modes; the pencil on a channel renames, recolours, regroups or removes it |
| Temporary session | A session of any service or site that is never saved and is erased when the app locks or closes |
| Vault | Face ID, app passcode, second passcode that opens an empty deck, screen shield, link check, tracker blocking, clipboard clearing, plain icon, full wipe |
| Look | Four skins (Ice, Violet, Flare, Gold) |
| More tools | Blur messages until tapped, transcript, translate and style a draft, save a draft, pin a chat to the deck, fill-in quick replies |
| WhatsApp menus | Holding a message or a chat opens WhatsApp's own menu for it |
| Screen report | Lists sizes, positions and icon names of the open WhatsApp page, with no names or messages, for fixing a screen that looks wrong |
| About | Version, build, source commit, phone model, the WhatsApp Web version on each line, version history |

## How it works

| Part | Approach |
|---|---|
| Isolation | Every channel gets its own `WKWebsiteDataStore`, keyed by the channel's id. Cookies, storage and sign-ins never cross between channels. A temporary session uses a non-persistent store. |
| Desktop pages on a phone | WhatsApp Web, WeChat and Messenger are loaded as desktop pages. A script injected into each WhatsApp line (`Resources/mobile.js`) finds the pane layout, shows the chat list or the open chat one at a time, and keeps menus and dialogs on the screen. |
| The deck | The same script reads the visible chat list (name, time, preview, unread count, who spoke last) and hands it to the app. The app never reads message history and never calls a private API. |
| Alerts | A page announces a new message through the browser notification call. The app stands in for that call and raises a real iOS alert. |
| Background | A silent audio session keeps the app and its pages running in the background so alerts still arrive. It can be switched off in Settings. |
| Lock | Passcodes are stored as salted SHA-256 hashes in the Keychain, readable only while the phone is unlocked and never synced. |
| Link check | A tapped link that leaves the service is checked by name before it opens: plain http, look-alike letters, bare number addresses, shorteners, and names that imitate well-known brands. Tracking tags are removed from the link. |
| Removal | Removing a channel erases its profile from the phone. If iOS is not ready to release it, the erase is tried again and finished at the next start. |

## Install

Switchboard is not on the App Store. It is built in the cloud and sideloaded.

| Step | Action |
|---|---|
| 1 | Take `Switchboard.ipa` from the `builds` branch |
| 2 | Open Sideloadly on a computer, pick the ipa, enter an Apple ID, Start |
| 3 | First install only: trust the Apple ID under Settings, General, VPN & Device Management, and turn on Developer Mode under Privacy & Security |

A free Apple ID signs the app for 7 days. Sideloadly's automatic refresh renews it while the computer and the iPhone share Wi-Fi, and the app alerts the day before the signing runs out. Installing a new build over the old one keeps the linked channels; deleting the app loses them.

## Build

| Item | Detail |
|---|---|
| Needs | iOS 17.4 or later |
| Project | `project.yml` (XcodeGen); the Xcode project is generated, not committed |
| Cloud build | `.github/workflows/build.yml` builds an unsigned ipa on every push to `main` and puts it, with any compile errors, on the `builds` branch |
| Local build | `brew install xcodegen && xcodegen generate`, then open `Switchboard.xcodeproj` in Xcode |
| Fonts | Chakra Petch and IBM Plex Mono, fetched at build time under the SIL Open Font License |
| Alert tones | Generated by `Tools/tones.py` (Python with NumPy), so no third-party sound files are used |

## Layout

| Path | Purpose |
|---|---|
| `Sources/Models.swift` | Services, channels, replies, follow-ups, notes, feed rows |
| `Sources/Store.swift` | App state, saving, channels, alerts, tools, lock and wipe |
| `Sources/ChannelWebView.swift` | One channel's page: profile, links, downloads, text insert, alert bridge |
| `Sources/Security.swift` | Keychain codes, link check, tracker rules, signing expiry, alert taps |
| `Sources/Theme.swift` | Colours, fonts and shared controls |
| `Sources/App.swift` | Start, tabs, lock screen, keypad |
| `Sources/Deck.swift` | Ops deck and the channel screen |
| `Sources/Sections.swift` | Follow-ups, Network, Vault |
| `Sources/Settings.swift` | Tones, alerts, quiet hours, look |
| `Sources/Sheets.swift` | Command bar, new chat, quick replies, add channel, follow-up, relay, dossier, passcode, link check |
| `Sources/About.swift` | Version details and version history |
| `Resources/mobile.js` | Runs inside each WhatsApp line: fits the page to the phone and reads the chat list for the deck |
| `Tools/tones.py` | Writes the alert tones into `Resources` |

## Limits

| Limit | Detail |
|---|---|
| The services draw their own pages | Messages and feeds are shown by each service. The deck reads only the WhatsApp chat list, and only on the phone. |
| Alerts need the app running | Message alerts arrive with the app open or in the background. Once it is swiped away or iOS closes it, only follow-ups alert. |
| "Waiting" is an estimate | It covers unread chats and chats where the other side spoke last in the past week. Hold a row to clear it. |
| Nothing sends on its own | Quick replies and prepared messages go into the message box. A person presses send. |
| The page layout can change | `mobile.js` depends on how WhatsApp Web lays out its page. When WhatsApp changes it, the fit may need an update. The screen report exists for that. |
| The lock protects this app only | The passcodes and the wipe cover what is in Switchboard, not the phones that hold the numbers. |
| No automated tests | The cloud build checks that the app compiles. Behaviour is checked by hand on a phone. |

## Terms of the services

Switchboard is an independent project. It is not affiliated with, endorsed by or supported by WhatsApp, Meta, Telegram, Tencent, X, LinkedIn, Google or Microsoft, and their names are used only to say which pages it opens. Each service's own terms of use apply to how its page is used, including inside this app. Check them before relying on Switchboard for an account that matters.

## License

MIT. See [LICENSE](LICENSE).
