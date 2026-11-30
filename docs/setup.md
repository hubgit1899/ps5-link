# Set up PS5 Link

Download the [Apple Silicon ZIP](https://github.com/hubgit1899/ps5-link/releases/latest), extract it, and move **PS5 Link.app** to Applications. Open **Setup Guide…** in the app window or controller menu for an offline copy of the steps and copy buttons for the network values.

## 1. Connect the Mac and PS5

Connect the Mac to Wi-Fi and confirm that it can load a website. Connect an Ethernet cable directly from the PS5 to your Mac’s Ethernet port, a USB Ethernet adapter, or a USB-C monitor’s Ethernet port. If you use a monitor hub, make sure its USB connection stays assigned to the Mac even if the screen is showing the PS5.

## 2. Start sharing

Turn on the PS5. In PS5 Link, leave the Ethernet adapter on **Automatic** and click **Start Sharing**. If several Ethernet ports are connected, choose the one connected to the PS5. Approve the macOS administrator prompt on first use or when updating the app.

## 3. Configure Wired LAN on the PS5

Open **Settings → Network → Settings → Set Up Internet Connection**. Select **Set Up Wired LAN** and open **Advanced Settings**. Enter these values, then connect. See [PlayStation’s wired connection instructions](https://www.playstation.com/en-us/support/connectivity/internet-connect-playstation/).

| Setting | Value |
| --- | --- |
| IP Address Settings | Manual |
| IP Address | `192.168.73.2` |
| Subnet Mask | `255.255.255.0` |
| Default Gateway | `192.168.73.1` |
| DNS Settings | Manual |
| Primary DNS | `1.1.1.1` |
| Secondary DNS | `8.8.8.8` |
| MTU Settings | Automatic |
| Proxy Server | Do Not Use |

## 4. Test the connection

On the PS5, open **Settings → Network → Connection Status → Test Internet Connection**. Check that **Internet Connection** shows **Successful**. “Sharing is on” in PS5 Link confirms the Mac has configured sharing. The PS5 test confirms the console has internet access.

## Downloads and sleep

Keep the Mac connected to power with its lid open. PS5 Link prevents idle system sleep during sharing, and the display can still turn off. Closing the lid or putting the Mac to sleep manually can interrupt the connection. After a Mac restart, open PS5 Link and click **Start Sharing** again.

If you need an independent keep-awake session outside PS5 Link, Vorssaint has a **Keep Awake** tool for that. PS5 Link supplies its own idle-sleep protection during sharing. [Vorssaint Keep Awake](https://vorssaint.com/#features)

If the app or console reports a problem, see [Troubleshooting](troubleshooting.md).
