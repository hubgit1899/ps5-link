# Changelog

## 1.8

- Open the offline Setup Guide in a native window from the main app or controller menu.
- Show the complete PS5 wired settings with individual address copy buttons and Copy All Settings.
- Explain the eduroam and 802.1X use case in the README, with a focused setup guide and sleep troubleshooting.

## 1.7

- Make Automatic Ethernet selection the default; inactive remembered ports no longer override a connected port.
- Share the adapter-selection policy between the native UI and background worker.
- Refresh adapters on network events and before Start; store explicit overrides by hardware address.
- Follow reconnects, renumbering and replacements; avoid taking over an existing IPv4 network and require a choice when multiple new ports qualify.
- Add selection and automatic-worker regression tests.

## 1.6.1

- Correct false Internet Sharing conflicts when its preferences file is absent or its enabled value is Boolean false.
- Add regression tests using actual plist fixtures.

## 1.6

- Compact the native menu’s traffic header and graph.
- Add Open PS5 Link with minimized-window restoration.

## 1.5

- Replace popover workarounds with native NSStatusItem/NSMenu tracking.

## 1.4

- Add an authenticated, socket-activated privileged controller with one-time setup approval.
- Fix concurrent worker/parent Stop cleanup.

Earlier iterations established the native UI, icon, bounded traffic graph, event-driven recovery, scoped PF NAT and single-instance guard.

Known unresolved: intermittent menu dismissal; Developer ID/notarized distribution is not yet implemented.
