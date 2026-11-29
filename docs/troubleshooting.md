# Troubleshooting

## macOS will not open the app

The current release is locally/ad-hoc signed and is not notarized by Apple. Download from this repository’s Releases page in Safari or Chrome, fully extract the ZIP, and move the app to Applications.

If macOS identifies an unverified developer, use its app-specific **System Settings → Privacy & Security → Open Anyway** option only if you trust this release. Do not disable Gatekeeper globally.

Some sandboxed desktop download/chat apps attach a stricter quarantine flag that causes “File created by an AppSandbox, exec/open not allowed.” A browser download may avoid that transfer-specific block. A generic “can’t be opened” alert alone does not identify the cause.

For diagnosis, these commands do not modify security settings:

```bash
ls -l "/Applications/PS5 Link.app/Contents/MacOS/PS5Link"
codesign --verify --deep --strict --verbose=2 "/Applications/PS5 Link.app"
spctl --assess --type execute --verbose=4 "/Applications/PS5 Link.app"
```

Signature integrity and Gatekeeper acceptance are separate checks. Report the actual output, macOS version and chip type in an issue; omit serial numbers, credentials, and unrelated logs. See [Apple’s first-launch guidance](https://support.apple.com/en-us/102445).

## Wrong port or waiting for Ethernet

Use version 1.7 or later and leave **Automatic** selected. Connect the PS5 directly to the monitor/adapter’s Ethernet port. Ensure the monitor’s USB upstream connection or KVM is assigned to the Mac, even if its display input is the PS5.

Automatic mode follows a suitable connected port and resumes after reconnection. With multiple eligible Ethernet connections, choose the PS5 adapter manually. A manual override follows that adapter’s physical identity; choose Automatic again to permit replacement with another adapter.

## Internet Sharing warning while the switch is off

Version 1.6.1 fixed false conflicts caused by a missing Internet Sharing preferences file or a Boolean `false` value. Replace older builds and approve the helper update. Genuine macOS Internet Sharing conflicts still require turning that service off. Screen Sharing is unrelated.

## Administrator prompt after updating

Expected: this local build pins authorization to an exact approved executable. Setup and updates need approval; routine Start/Stop does not. An update may briefly stop the previous sharing session. The service never saves your password.

## PS5 has no internet or NAT Type 3

Check the manual PS5 settings in the README and test its connection. Verify that the Mac itself has working Wi-Fi and that a VPN has not replaced the internet route. “Sharing is on” is local routing status, not proof of console connectivity. Upstream NAT/firewall restrictions cannot be removed by this app.

## Menu stays open

Intermittent outside-click dismissal has been reported and remains unresolved. Quit and reopen the UI; use **Keep Sharing and Quit** to preserve a running session. If reporting it, include whether another app was full-screen and the sequence that triggered it. Do not include private desktop content in screenshots.

## Removing the app

Use **PS5 Link → Remove Background Service…** before deleting the app. This stops sharing and removes its installed controller. Deleting the app alone does not unregister that service.
