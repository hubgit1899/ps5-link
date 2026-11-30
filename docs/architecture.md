# Architecture

## Components

| File | Responsibility |
| --- | --- |
| [App.swift](../Sources/App/App.swift) | Native AppKit window, menu, service client, and transfer rates |
| [SetupGuide.swift](../Sources/App/SetupGuide.swift) | Offline setup window and copyable PS5 settings |
| [TrafficGraph.swift](../Sources/App/TrafficGraph.swift) | In-memory 60-second traffic graph |
| [AdapterSelection.swift](../Sources/Shared/AdapterSelection.swift) | Shared Ethernet discovery, selection policy, and UI network notifications |
| [Control.swift](../Sources/Shared/Control.swift) | Unix-socket protocol and request validation |
| [Controller.swift](../Sources/SharingService/Controller.swift) | Root controller, peer authentication, and helper invocation |
| [NetworkWatch.swift](../Sources/SharingService/NetworkWatch.swift) | Network-change observer and adapter selector used by the worker |
| [helper.sh](../Sources/SharingService/helper.sh) | Session lifecycle, PF NAT, interface alias, forwarding ownership, recovery, and cleanup |
| [install-service.sh](../Sources/SharingService/install-service.sh) | Administrator-authorized service installation, updates, and removal |
| [Icon.swift](../scripts/Icon.swift), [package-icon.py](../scripts/package-icon.py) | Build-time app-icon generation |

## Data path

The Mac forwards packets in the kernel. A rule in `com.apple/ps5link` NATs traffic from `192.168.73.2` through Wi-Fi. The Ethernet interface receives a temporary `192.168.73.1/24` alias. The app does not implement DHCP, a proxy, or a VPN.

Cleanup tracks ownership of the alias, NAT rule, PF reference, and forwarding setting. It removes the app’s own resources rather than flushing global firewall configuration. Stop waits for worker exit cleanup before attempting parent cleanup.

## Authorization

The UI runs as the logged-in user. The root controller is installed under `/Library/PrivilegedHelperTools/local.ps5link.controller/`; launchd registers `/Library/LaunchDaemons/local.ps5link.controller.plist` and owns `/private/var/run/local.ps5link.controller.sock`.

The socket is accessible to local clients, but requests are authenticated before processing: kernel peer audit token, dynamic Security.framework code validation against the approved executable hash, approved UID, and current console UID must match. Authentication is repeated after reading the request. The API accepts only ping, stop, or start with a validated `enN` identifier or literal `auto`; it cannot execute arbitrary commands or install updates.

The controller runs on demand and exits after 15 seconds idle. Credentials are not stored. A replacement build requires an explicit native administrator approval to update the pinned trust and installed resources.

## Recovery and selection

Session state lives in `/private/var/run/local.ps5link.session`. The launchd session worker observes SystemConfiguration changes; a 60-second fallback covers PF and forwarding changes. Automatic selection uses actual Link/Active state and hardware addresses, excludes ports with unrelated IPv4 configuration, and preserves the current adapter while it remains eligible. Switching physical adapters releases old ownership before recording the replacement.

A single new eligible port can be selected automatically. None means wait; several without an eligible current adapter require a manual choice. Manual choices are remembered by MAC address, not an unstable BSD number.

The UI uses filesystem and network notifications. Transfer counters are sampled only when the window or menu is visible. No packet payloads, Wi-Fi credentials, or telemetry are collected.

## Native menu behavior

The status item owns a normal `NSMenu`; its custom header is display-only. Commands are standard `NSMenuItem` actions. Do not add a second programmatic opening path, global input monitors, manual popover placement, or app activation merely to open the menu: earlier approaches caused full-screen clipping and tracking regressions.

## Testing boundaries

Automated tests cover selection policy, plist representations, worker recovery, rollback and stop cleanup using temporary fixtures and mocked networking commands. Real monitor reconnect and download recovery were also checked on an Apple Silicon Mac. CI cannot verify physical hardware, native permission prompts, console internet access, or full-screen menu dismissal. Report these separately rather than treating a successful build as end-to-end verification.
