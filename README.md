# Switchboard for iPhone

One app for my WhatsApp lines, Telegram, Instagram, X, LinkedIn, Facebook and mail. Each channel is the service's own web page in its own sealed profile on the phone. Author: Elias Dan Phiri.

## What is in it

| Area | Contents |
|---|---|
| Ops deck | Unread per channel, who is waiting on me, one feed across the WhatsApp lines, command bar |
| Channel screen | The service's page, plus Replies, Remind, Note, Relay and Translate |
| Follow-ups | Alerts on the phone at a set time, with an optional message ready to insert |
| Message alerts | An iOS alert for a new message on any line, with the app open or in the background; unread badge on the icon; Cloak on shows the line name only |
| Network | WhatsApp lines, social and mail channels, burner line, focus modes; the pencil on a channel renames, recolours, regroups or removes it |
| Vault | Face ID, app passcode, decoy passcode, screen shield, link check, tracker blocking, clipboard clearing, plain icon, panic wipe, four skins (Ice, Violet, Flare, Gold) |
| About | Vault, About Switchboard: version, build, source commit, this phone, the WhatsApp Web version on each line, version history |
| Burner | A throwaway session of any service or site, erased when the app locks or closes |
| More tools | Cloak, transcript, translate and style my draft, save my draft, pin a chat to the deck, fill-in quick replies |
| WhatsApp menus | Holding a message or a chat opens WhatsApp's own menu for it |
| Screen report | Holding the back or reload button in a channel lists sizes, positions and icon names of the open WhatsApp page, with no names or messages, for fixing a screen that looks wrong |

## Install

| Step | Action |
|---|---|
| 1 | Take `Switchboard.ipa` from the `builds` branch |
| 2 | Open Sideloadly on the PC, pick the ipa, enter the Apple ID, Start |
| 3 | First install only: trust the Apple ID under Settings, General, VPN & Device Management, and turn on Developer Mode under Privacy & Security |

A free Apple ID signs the app for 7 days. Sideloadly's automatic refresh renews it while the PC and iPhone share Wi-Fi. Installing a new build over the old one keeps the linked channels; deleting the app loses them.

## Build

| Item | Detail |
|---|---|
| Needs | iOS 17.4 or later |
| Project | `project.yml` (XcodeGen); the Xcode project is generated |
| Cloud build | `.github/workflows/build.yml` builds an unsigned ipa on every push to `main` and puts it, with any compile errors, on the `builds` branch |
| Fonts | Chakra Petch and IBM Plex Mono, fetched at build time under the SIL Open Font License |

## Layout

| Path | Purpose |
|---|---|
| `Sources/Models.swift` | Services, channels, replies, follow-ups, notes, feed rows |
| `Sources/Store.swift` | App state, saving, channels, tools, lock and wipe |
| `Sources/ChannelWebView.swift` | One channel's page: profile, links, downloads, text insert |
| `Sources/Security.swift` | Keychain codes, link check, tracker rules, signing expiry, alert taps |
| `Sources/Theme.swift` | Colours, fonts and shared controls |
| `Sources/App.swift` | Start, tabs, lock screen, keypad |
| `Sources/Deck.swift` | Ops deck and the channel screen |
| `Sources/Sections.swift` | Follow-ups, Network, Vault |
| `Sources/Sheets.swift` | Command bar, new chat, quick replies, add channel, follow-up, relay, dossier, passcode, link check |
| `Resources/mobile.js` | Runs inside each WhatsApp line: fits the page to the phone and reads the chat list for the deck |

## Limits

- Messages and feeds are drawn by each service. The deck reads only the WhatsApp chat list, and only on the phone.
- Message alerts need the app running, open or in the background. Once it is swiped away or iOS closes it, only follow-ups alert.
- "Waiting on me" covers unread chats and chats where the other side spoke last in the past week. Hold a row to clear it.
- Nothing sends on its own. Quick replies and prepared messages go into the message box; I press send.
- The decoy passcode and the panic wipe protect what is in this app, not the phones that hold the numbers.
