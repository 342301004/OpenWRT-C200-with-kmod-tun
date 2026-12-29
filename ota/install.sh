#!/bin/bash
set -euo pipefail
src=$(dirname "$0")
dst=$1
mkdir -p "$dst"/{usr/share/{c200-ota,luci/menu.d,rpcd/acl.d},usr/libexec/rpcd,usr/sbin,etc/{uci-defaults,config},lib/upgrade/keep.d,www/luci-static/resources/view/system}
mkdir -p "$dst/etc/rc.d"
install -m755 "$src/app-guard" "$dst/usr/share/c200-ota/app-guard"
# Run before network startup. OpenWrt invokes S* with the boot argument.
ln -sf ../../usr/share/c200-ota/app-guard "$dst/etc/rc.d/S18c200-app-guard"
install -m755 "$src/apps" "$dst/usr/share/c200-ota/apps"
install -m755 "$src/client" "$dst/usr/sbin/c200-ota"
install -m755 "$src/schedule" "$dst/usr/share/c200-ota/schedule"
install -m755 "$src/rpc" "$dst/usr/libexec/rpcd/c200ota"
install -m644 "$src/view.js" "$dst/www/luci-static/resources/view/system/c200ota.js"
case "${GITHUB_REF:-}" in
    refs/heads/test) installed=test;;
    *) installed=stable;;
esac
echo "$installed" > "$dst/usr/share/c200-ota/channel"
echo "$2 $3" > "$dst/usr/share/c200-ota/version"
if [ -s "$4" ]; then install -m644 "$4" "$dst/usr/share/c200-ota/public.pem"; fi
cat > "$dst/usr/share/luci/menu.d/c200ota.json" <<'JSON'
{"admin/system/c200ota":{"title":"C-200 OTA","order":72,"action":{"type":"view","path":"system/c200ota"},"depends":{"acl":["c200ota"]}}}
JSON
cat > "$dst/usr/share/rpcd/acl.d/c200ota.json" <<'JSON'
{"c200ota":{"description":"C-200 OTA","read":{"ubus":{"c200ota":["status"]}},"write":{"ubus":{"c200ota":["check","prepare","apply","auto","manual","stable","test","schedule"]}}}}
JSON
cat > "$dst/usr/share/rpcd/acl.d/c200-software.json" <<'JSON'
{"luci-app-package-manager":{"description":"C-200 package updates","write":{"ubus":{"c200ota":["upgradeall","progress","cancelreboot"]}}}}
JSON
printf "config ota 'main'\n\toption channel 'stable'\n\toption mode 'manual'\n\toption time '00:00'\n" > "$dst/etc/config/c200ota"
printf '%s\n' /etc/c200-ota-backup.tgz /etc/config/c200ota > "$dst/lib/upgrade/keep.d/c200ota"
cat > "$dst/etc/uci-defaults/95-c200ota" <<'CRON'
/usr/share/c200-ota/schedule init || exit 1
exit 0
CRON
chmod 755 "$dst/etc/uci-defaults/95-c200ota"

cat > "$dst/etc/uci-defaults/zz-c200-language" <<'LANGUAGE'
# Keep explicit language choices when restoring a configuration.
[ -f /etc/config/luci ] || exit 1
case "$(uci -q get luci.main.lang)" in
    ''|auto) uci set luci.main.lang='en' || exit 1 ;;
esac
exit 0
LANGUAGE
chmod 755 "$dst/etc/uci-defaults/zz-c200-language"

# The build-only iStore feed has no index on the OpenWrt snapshot mirror.
cat > "$dst/etc/uci-defaults/99-c200-apk" <<'FEEDS'
list=/etc/apk/repositories.d/distfeeds.list
[ -f "$list" ] || exit 0
bad='^[[:space:]]*https://downloads[.]openwrt[.]org/snapshots/packages/aarch64_cortex-a53/istore/packages[.]adb[[:space:]]*$'
if grep -q "$bad" "$list"; then
    sed -i "s|${bad}|# &|" "$list" || exit 1
    ! grep -q "$bad" "$list" || exit 1
fi
exit 0
FEEDS
chmod 755 "$dst/etc/uci-defaults/99-c200-apk"
