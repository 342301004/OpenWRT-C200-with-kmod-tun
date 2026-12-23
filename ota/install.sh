#!/bin/bash
set -euo pipefail
src=$(dirname "$0")
dst=$1
mkdir -p "$dst"/{usr/share/{c200-ota,luci/menu.d,rpcd/acl.d},usr/libexec/rpcd,usr/sbin,etc/{uci-defaults,config},lib/upgrade/keep.d,www/luci-static/resources/view/system}
install -m755 "$src/client" "$dst/usr/sbin/c200-ota"
install -m755 "$src/rpc" "$dst/usr/libexec/rpcd/c200ota"
install -m644 "$src/view.js" "$dst/www/luci-static/resources/view/system/c200ota.js"
echo "$2 $3" > "$dst/usr/share/c200-ota/version"
if [ -s "$4" ]; then install -m644 "$4" "$dst/usr/share/c200-ota/public.pem"; fi
cat > "$dst/usr/share/luci/menu.d/c200ota.json" <<'JSON'
{"admin/system/c200ota":{"title":"C-200 OTA","order":72,"action":{"type":"view","path":"system/c200ota"},"depends":{"acl":["c200ota"]}}}
JSON
cat > "$dst/usr/share/rpcd/acl.d/c200ota.json" <<'JSON'
{"c200ota":{"description":"C-200 OTA","read":{"ubus":{"c200ota":["status"]}},"write":{"ubus":{"c200ota":["check","prepare","apply","auto","manual"]}}}}
JSON
printf "config ota 'main'\n\toption mode 'manual'\n" > "$dst/etc/config/c200ota"
printf '%s\n' /etc/c200-ota-backup.tgz /etc/config/c200ota > "$dst/lib/upgrade/keep.d/c200ota"
cat > "$dst/etc/uci-defaults/95-c200ota" <<'CRON'
mkdir -p /etc/crontabs
touch /etc/crontabs/root
# Replace the previous schedule restored by sysupgrade and remove duplicate entries.
sed -i '\@^[[:space:]]*\(17\|30\) 4 \* \* \* /usr/sbin/c200-ota daily[[:space:]]*$@d' /etc/crontabs/root || exit 1
echo '30 4 * * * /usr/sbin/c200-ota daily' >> /etc/crontabs/root || exit 1
/etc/init.d/cron enable
/etc/init.d/cron restart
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
