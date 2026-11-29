# PS5 Link

A lightweight, native macOS app that shares your Mac’s Wi-Fi with a PlayStation 5 through Ethernet.

[![Build and test](https://github.com/hubgit1899/ps5-link/actions/workflows/ci.yml/badge.svg)](https://github.com/hubgit1899/ps5-link/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

```mermaid
flowchart LR
    WiFi[Wi-Fi internet] --> Mac[Mac running PS5 Link]
    Mac --> Ethernet[USB-C monitor or Ethernet adapter]
    Ethernet --> PS5[PlayStation 5]
```

## What it does

- **Automatic Ethernet selection:** picks a suitable connected port instead of relying on saved interface numbers.
- **Reconnects automatically:** follows adapter renumbering and replacement, including while the app window is closed.
- **Native menu-bar controls:** status, live transfer rates, a small traffic graph, and Start/Stop.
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

1. Download the Apple Silicon ZIP from [Releases](https://github.com/hubgit1899/ps5-link/releases/latest), preferably using Safari or Chrome.
2. Extract it with Archive Utility and copy **PS5 Link.app** to Applications.
3. Connect the monitor/adapter and PS5 Ethernet cable. Turn on the PS5.
4. Open PS5 Link, leave **Automatic** selected, and click **Start Sharing**.
5. Approve the initial macOS administrator prompt.

**Current releases are ad-hoc signed, not Developer ID signed or notarized.** macOS may require an owner-approved first launch. See [installation troubleshooting](docs/troubleshooting.md). Replacing the app with a new build requires one service-update approval because authorization is pinned to the exact approved executable; routine Start/Stop does not.

### Configure the PS5 once

Go to **Settings → Network → Settings → Set Up Internet Connection → Wired LAN → Advanced Settings**.

| Setting | Value |
| --- | --- |
| IP address | Manual: `192.168.73.2` |
| Subnet mask | `255.255.255.0` |
| Default gateway | `192.168.73.1` |
| DNS | Manual: `1.1.1.1` and `8.8.8.8` |
| MTU | Automatic |
| Proxy | Do Not Use |

Run **Test Internet Connection** on the PS5. “Sharing is on” confirms the Mac’s local setup; the console test confirms internet access.

## Everyday use

Keep the Mac powered and its lid open. The display may turn off. Closing the app window leaves the menu-bar controls available; quitting offers a choice to stop sharing or keep it running. Sharing ends at the next Mac restart.

The displayed rates are Ethernet traffic, including overhead, not an internet speed test. Downloads to the PS5 appear as traffic sent by the Mac.

To uninstall fully, choose **PS5 Link → Remove Background Service…**, approve removal, then delete the app.

## Build and test

On an Apple Silicon Mac with Xcode or Apple Command Line Tools and Python 3:

```bash
git clone https://github.com/hubgit1899/ps5-link.git
cd ps5-link
bash build.sh
```

The app is written to `build/PS5 Link.app`. The build also runs the automated tests and verifies the code signature. It does **not** install the privileged service or modify live network settings. No package-manager dependencies are required.

GitHub Actions builds, tests, and packages changes on an Apple Silicon runner for pushes and pull requests.

To create a distributable archive after building:

```bash
python3 package-release.py
```

The ZIP and SHA-256 checksum are written to `dist/`. The archive includes the app, setup guide, MIT license, and public source.

## Scope and known limitations

- Intended for one directly connected PS5 and a Wi-Fi uplink. Existing Ethernet networks and conflicting use of `192.168.73.0/24` are rejected.
- University/ISP NAT Type 3 is outside this app’s control; it does not promise Type 2 or unrestricted online gaming.
- VPN routes that replace the Wi-Fi internet route pause sharing.
- An intermittent menu dismissal issue has been reported. Restarting the UI recovered it, but a permanent cause/fix has not been established.
- The service installer uses the older launchd installation approach for macOS 12 compatibility. Migration to `SMAppService` and Developer ID/notarized distribution remain future work.

See [architecture](docs/architecture.md), [troubleshooting](docs/troubleshooting.md), [contributing](CONTRIBUTING.md), and [release history](CHANGELOG.md).

## License

[MIT](LICENSE) · Copyright 2026 Junaid Alam.

Independent project; not affiliated with Sony or Apple.
