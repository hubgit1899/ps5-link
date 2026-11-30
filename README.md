# PS5 Link

A native macOS app that shares your Mac’s Wi-Fi with a PS5 over Ethernet. Built for campus setups where the Mac can join enterprise Wi-Fi such as eduroam but the console cannot connect directly.

[![Build and test](https://github.com/hubgit1899/ps5-link/actions/workflows/ci.yml/badge.svg)](https://github.com/hubgit1899/ps5-link/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

## Why PS5 Link exists

The Mac was online on campus Wi-Fi, but the PS5 needed a wired connection. macOS Internet Sharing refused to share that connection because it was protected by 802.1X, the authentication used by networks such as eduroam.

PS5 Link uses the Mac’s existing Wi-Fi connection and routes traffic to a single directly connected PS5 through Ethernet. The Mac still signs in to eduroam as usual. The PS5 uses a manual wired configuration provided in the app. Use PS5 Link on networks that allow you to share the connection.

```mermaid
flowchart LR
    WiFi[Enterprise Wi-Fi or eduroam] --> Mac[Mac running PS5 Link]
    Mac --> Ethernet[USB-C monitor or Ethernet adapter]
    Ethernet --> PS5[PlayStation 5]
```

## What it does

- **Automatic Ethernet selection:** picks a suitable connected port instead of relying on saved interface numbers.
- **Reconnects automatically:** follows adapter renumbering and replacement, including while the app window is closed.
- **Native menu-bar controls:** status, live transfer rates, a small traffic graph, and Start/Stop.
- **Native Setup Guide:** cable and PS5 instructions with copyable network settings, available offline from the window or menu bar.
- **One setup approval:** a small, authenticated background service handles subsequent Start/Stop requests.
- **Uses macOS networking:** kernel forwarding, scoped PF NAT rules, launchd, and SystemConfiguration notifications. No proxy, VPN engine, or third-party runtime.

Automatic mode keeps an eligible current adapter stable. If multiple new ports qualify, it asks you to select the PS5 port. A cable link cannot prove the connected device is a PS5; this app is intended for a direct Ethernet connection to one console.

## Requirements

- Apple Silicon Mac, macOS 12 or later.
- Administrator access for service installation.
- A working Wi-Fi connection.
- Ethernet from the Mac to the PS5, using a USB-C monitor’s Ethernet hub, an adapter, or built-in Ethernet.

Intel Macs are not supported by the packaged build. macOS Internet Sharing must be off while PS5 Link is active. Only networks you are authorized to share should be used.

## Install

Download the Apple Silicon ZIP from [Releases](https://github.com/hubgit1899/ps5-link/releases/latest), preferably using Safari or Chrome. Extract it and move **PS5 Link.app** to Applications. Open the app and click **Setup Guide…** to follow the Mac and PS5 steps. The same steps are available in the [written setup guide](docs/setup.md).

**Current releases are ad-hoc signed, not Developer ID signed or notarized.** macOS may require an owner-approved first launch. See [installation troubleshooting](docs/troubleshooting.md). Replacing the app with a new build requires one service-update approval because authorization is pinned to the exact approved executable; routine Start/Stop does not.

## Everyday use

Keep the Mac powered and its lid open during downloads. PS5 Link already prevents idle system sleep during a sharing session, and the display may turn off. See [sleep and Keep Awake](docs/setup.md#downloads-and-sleep).

Closing the app window leaves the menu-bar controls available. Quitting offers a choice to stop sharing or keep it running. After a Mac restart, open PS5 Link and click **Start Sharing** again.

The displayed rates are Ethernet traffic, including overhead, not an internet speed test. Downloads to the PS5 appear as traffic sent by the Mac.

To uninstall fully, choose **PS5 Link → Remove Background Service…**, approve removal, then delete the app.

## Build and test

On an Apple Silicon Mac with Xcode or Apple Command Line Tools and Python 3:

```bash
git clone https://github.com/hubgit1899/ps5-link.git
cd ps5-link
bash scripts/build.sh
```

The app is written to `build/PS5 Link.app`. The build also runs the automated tests and verifies the code signature. It does **not** install the privileged service or modify live network settings. No package-manager dependencies are required.

GitHub Actions builds, tests, and packages changes on an Apple Silicon runner for pushes and pull requests.

To create a distributable archive after building:

```bash
python3 scripts/package-release.py
```

The ZIP and SHA-256 checksum are written to `dist/`. The archive includes the app with its native Setup Guide, MIT license, and public source.

## Repository layout

| Folder | Contents |
| --- | --- |
| [Sources/App](Sources/App) | macOS windows, setup guide, and menu bar |
| [Sources/SharingService](Sources/SharingService) | Background service, network watcher, and installer |
| [Sources/Shared](Sources/Shared) | Adapter selection and communication with the sharing service |
| [Tests](Tests) | Adapter and sharing regression tests |
| [scripts](scripts) | Build, icon generation, and release packaging |
| [docs](docs) | Setup, troubleshooting, and architecture |

## Scope and known limitations

- Intended for one directly connected PS5 and a Wi-Fi uplink. Existing Ethernet networks and conflicting use of `192.168.73.0/24` are rejected.
- A working Mac internet connection is required. The Mac still handles Wi-Fi authentication, and the university or ISP still controls upstream NAT and firewall behavior.
- VPN routes that replace the Wi-Fi internet route pause sharing.
- An intermittent menu dismissal issue has been reported. Restarting the UI recovered it, but a permanent cause/fix has not been established.
- The service installer uses the older launchd installation approach for macOS 12 compatibility. Migration to `SMAppService` and Developer ID/notarized distribution remain future work.

See [architecture](docs/architecture.md), [troubleshooting](docs/troubleshooting.md), [contributing](CONTRIBUTING.md), and [release history](CHANGELOG.md).

## License

[MIT](LICENSE) · Copyright 2026 Junaid Alam.

Independent project; not affiliated with Sony or Apple.
