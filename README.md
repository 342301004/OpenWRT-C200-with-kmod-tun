# OpenWrt for Arista C-200

This firmware is for **Arista C-200** access points already running a compatible OpenWrt installation (`qualcommax/ipq60xx`). It includes a matching kernel and `kmod-tun` for Tailscale. The sysupgrade image cannot be installed directly from the original Arista firmware.

## Install or upgrade

1. Download the C-200 image from [Releases](https://github.com/342301004/OpenWRT-C200-with-kmod-tun/releases) or extract it from a [C200 firmware archive](https://github.com/342301004/OpenWRT-C200-with-kmod-tun/actions/workflows/c200.yml). Select `openwrt-qualcommax-ipq60xx-arista_c-200-squashfs-sysupgrade.bin` and verify its SHA-256 checksum.
2. Connect over Ethernet if possible. In LuCI, open **System → Backup / Flash Firmware** and download a configuration backup. Store it securely off the device.
3. Choose **Flash image**, upload the `.bin` file and review the compatibility check. Stop if validation fails. Never force a flash.
4. Keep settings only when the existing configuration is compatible. A clean installation resets network settings and may disable Wi-Fi. Make sure you have wired access before resetting.
5. Confirm the upgrade and keep power connected until the device restarts. Reconnect to its management address and check the network interfaces and wireless settings.

## First use

Set a strong administrator password before enabling remote access. LuCI uses English on a clean installation. Upgrades retain an explicitly selected language. To switch to Simplified Chinese or change the theme, open **System → System → Language and Style**. Both Argon and Bootstrap are included.

| Service | Setup |
| --- | --- |
| Tailscale | Enable the service in LuCI, sign in and verify that the C-200 appears in your Tailscale device list. |
| AdGuard Home | Configure upstream DNS and choose a free listening port. If dnsmasq uses port 53, forward queries to AdGuard Home on a different port. Avoid forwarding them back to dnsmasq. |
| iStore | Install extensions compatible with this firmware. Kernel modules must match the installed kernel build. |
| ttyd | The web terminal is disabled on clean installations. Restrict access to a trusted management network and require authentication. |

## OTA updates

Open **System → C-200 OTA**. OTA requires an embedded verification key. If the page reports a missing key, install a trusted signed release manually using the steps above.

The default daily check runs at **00:00 (midnight)** in the device’s local time zone. Choose **Daily check time** and select **Save time** to change it. The new schedule takes effect immediately and survives reboots and upgrades that keep settings. Changing the time leaves the installation mode unchanged. Installation requires confirmation by default. To update now, select **Check for updates → Download and verify → Upgrade and keep settings**.

Automatic installation is optional. It restarts the device when a verified update is installed and briefly interrupts network access. OTA preserves settings and has **no automatic rollback**. Keep an offline backup even if the device has a local copy at `/etc/c200-ota-backup.tgz`.
