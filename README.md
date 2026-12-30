# OpenWrt for Arista C-200

[Signed releases](https://github.com/342301004/OpenWRT-C200-with-kmod-tun/releases) · [Firmware archives](https://github.com/342301004/OpenWRT-C200-with-kmod-tun/actions/workflows/c200.yml)

For **Arista C-200** access points running a compatible OpenWrt installation on `qualcommax/ipq60xx`. This sysupgrade image cannot install OpenWrt from the original Arista firmware.

## Install the firmware

1. Download the C-200 image and matching `SHA256SUMS` from the same release. For a build archive, extract the `C200-…` ZIP first. Use only this image.

   `openwrt-qualcommax-ipq60xx-arista_c-200-squashfs-sysupgrade.bin`

2. Verify the SHA-256 checksum. Connect over Ethernet and download a configuration backup from **System → Backup / Flash Firmware**. Store it securely off the device.
3. Select **Flash image**, upload the `.bin` and review the compatibility check. Stop if validation fails. Never force a flash.
4. Keep settings only if the existing configuration is compatible. A clean installation resets networking and may disable Wi-Fi. Arrange wired access before resetting.
5. Keep power connected until the device restarts. Reconnect to its management address, set a strong administrator password and check the network interfaces.

## Configure services

The firmware uses [C-200 LuCI](https://github.com/342301004/luci) with the [upstream Argon theme](https://github.com/jerrykuku/luci-theme-argon). LuCI starts in English. To select Simplified Chinese, Argon or Bootstrap, open **System → System → Language and Style**. An upgrade that keeps settings preserves an explicit language choice.

| Service | Setup |
| --- | --- |
| Tailscale | The matching TUN module is included. Enable the service in LuCI, sign in and verify that the C-200 appears in your Tailscale device list. |
| AdGuard Home | Configure upstream DNS and choose a free listening port. If dnsmasq uses port 53, forward queries to AdGuard Home on a different port. Avoid forwarding them back to dnsmasq. |
| iStore | Install extensions compatible with this firmware. Kernel modules must match the installed kernel build. |
| ttyd | The web terminal is disabled on clean installations. Restrict access to a trusted management network and require authentication. |

## Update over the air

Open **System → C-200 OTA**. If the verification key is missing, first install a trusted signed release manually. A change of signing key also requires a manual upgrade.

| Setting | Default | Behavior |
| --- | --- | --- |
| Update channel | Stable (main) | Beta uses signed pre-releases and requires manual installation. |
| Daily check time | 00:00 | Uses device local time. Check the time zone, choose a time and select **Save time**. |
| Installation | Manual confirmation | Select **Enable automatic installation** to install verified releases during the daily check. |

To install immediately, select **Check for updates → Download and verify → Upgrade and keep settings**. Checking again keeps a verified download for the same release. Switching channels clears pending downloads and resets installation to manual. The installed firmware stays in place. Returning to Stable requires a newer eligible stable release. A pending manual installation pauses scheduled checks until the image is installed or a new check is requested.

OTA preserves settings and restarts the device. Network access will be interrupted. **There is no automatic rollback.** Keep an offline backup even when a local backup exists at `/etc/c200-ota-backup.tgz`.

## Update installed packages

In **System → Software**, select **Update all** next to **Configure apk** to refresh the package lists automatically. One click updates eligible installed packages together. See the [package allowlist](ota/apps) for the supported tools, AdGuard Home and translation packages. Application translations do not update their corresponding services. Keep system libraries, networking, Wi-Fi, LuCI core, Tailscale, ttyd and iStore on the firmware update path. Each candidate must simulate as a single upgrade. Unsafe candidates are skipped (see `/tmp/c200-ota/apps.skipped` before reboot). Both joint simulations must match and contain only selected upgrades. An unexpected install result stops automatic reboot. These checks cannot guarantee service continuity or undo installed packages. Manual package operations remain independent. If the button is missing, open `/cgi-bin/luci/admin/system/c200-software` on the same router.

Before installation, Update all saves network, Wi-Fi, DHCP, firewall, OTA, management and AdGuard Home settings in `/etc/c200-app-backup/current` (root only). Avoid editing settings during installation. Changed UCI files are restored after installing. AdGuard Home YAML is restored only if missing or empty so schema migrations are preserved. Supported paths are YAML files directly in `/etc/adguardhome/` and legacy `/etc/adguardhome.yaml`. Unsupported paths, symlinks or a missing active configuration stop the update. Keep a separate offline backup.

On a scheduled Update all reboot, recovery runs once. After about two minutes, check `/etc/c200-app-backup/health` for changes to the previous IPv4 addresses on `br-wifi` and `br-lan`, AP count and previously running services including AdGuard Home. A DHCP uplink may change address. These checks do not test DNS responses or internet access.

Update all defaults to a device reboot 30 seconds after APK successfully changes packages. It requires reboot permission. Clear the checkbox before starting to skip it. The timer runs on the router even when the browser disconnects. Select **Cancel reboot** during the countdown. If LuCI is unreachable, use local SSH during the countdown to run `rmdir /tmp/c200-ota/lock/reboot-*`. Cancellation does not undo package changes.

Failed or unchanged transactions do not trigger this reboot. Individual package actions and the firmware schedule are independent. Back up first and use a local connection. A reboot interrupts all connections and cannot fix incompatible packages. Prefer firmware OTA for system changes. Check `/tmp/c200-ota/apps.status` and `/tmp/c200-ota/apps.log` before retrying an interrupted update.
