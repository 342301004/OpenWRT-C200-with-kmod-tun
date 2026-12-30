"""Adapt a checked-out upstream Arista port for the C-200 firmware."""
import hashlib
import os
import re
import shlex
from pathlib import Path

# Keep the board port's compatible LuCI revision when changing feed ownership.
lock = Path("main/openwrt.lock")
data = lock.read_text()
match = re.findall(r"^FEED_luci=[^\s^]+\^([0-9a-f]{40})$", data, re.M)
if len(match) != 1:
    raise SystemExit("Expected exactly one pinned LuCI revision")
luci_rev = match[0]
feed = f"FEED_luci=https://github.com/342301004/luci.git^{luci_rev}"
lock.write_text(re.sub(r"^FEED_luci=.*$", feed, data, flags=re.M))
print(feed)

seed = Path("main/config/ipq60xx.seed")
lines = seed.read_text().splitlines()
if "CONFIG_TARGET_DEVICE_qualcommax_ipq60xx_DEVICE_arista_c-200=y" not in lines:
    raise SystemExit("Upstream seed no longer selects the C-200")

# GNU tar needs target XZ support. Keep build dependencies separate from
# packages that must be verified in the final C-200 rootfs.
packages = "xz-utils xz tar libuci-lua mount-utils".split() + os.environ["REQUIRED"].split()
options = {"CONFIG_ALL_KMODS": "n", "CONFIG_LUCI_LANG_zh_Hans": "y"}
options.update({"CONFIG_PACKAGE_" + name: "y" for name in packages})


def managed(line):
    return line.removeprefix("# ").split("=", 1)[0].removesuffix(" is not set") in options


def before(marker, body):
    global source
    if source.count(marker) != 1:
        raise SystemExit(f"Unexpected upstream build layout at {marker!r}")
    source = source.replace(marker, body.rstrip() + "\n" + marker)


script = Path("main/build-main.sh")
source = script.read_text()
before('./scripts/feeds update -a', r'''echo "src-git istore https://github.com/istoreos/istore.git^${STORE_REV}" >> feeds.conf''')
# Backport openwrt/packages@44a872e before indexing the pinned package feed.
before('./scripts/feeds update -i', f'test "$(git -C feeds/luci rev-parse HEAD)" = "{luci_rev}" || exit 1' + "\n" + r'''ttyd_dir=feeds/packages/utils/ttyd
if grep -qx 'PKG_VERSION:=1[.]7[.]7' "$ttyd_dir/Makefile" && grep -qx 'PKG_RELEASE:=1' "$ttyd_dir/Makefile"; then
    mkdir -p "$ttyd_dir/patches"
    fix="$ttyd_dir/patches/110-run-libuv-loop-directly.patch"
    test ! -e "$fix" || exit 1
    cat > "$fix" <<'TTYD_FIX'
--- a/src/server.c
+++ b/src/server.c
@@ -610,7 +610,7 @@ int main(int argc, char **argv) {
     uv_signal_start(&signals[i], signal_cb, sig_nums[i]);
   }
 
-  lws_service(context, 0);
+  uv_run(server->loop, UV_RUN_DEFAULT);
 
   for (int i = 0; i < sig_count; i++) {
     uv_signal_stop(&signals[i]);
TTYD_FIX
    sed -i 's/^PKG_RELEASE:=1$/PKG_RELEASE:=2/' "$ttyd_dir/Makefile"
fi''')
scripts = Path(__file__).resolve().parent
patcher = shlex.quote(str(scripts / "software.py"))
# Invalidate the browser cache when the embedded Software action changes.
view_inputs = (scripts / "update-all.js", scripts / "software.py", scripts.parent / "ota/apps")
version = hashlib.sha256(b"".join(path.read_bytes() for path in view_inputs)).hexdigest()[:12]
before('# 6. configure and build', r'''test "$(git -C feeds/istore rev-parse HEAD)" = "$STORE_REV"
./scripts/feeds install -p istore luci-app-store luci-lib-taskd luci-lib-xterm taskd
./scripts/feeds install xz tar luci-compat luci-app-ttyd luci-app-adguardhome luci-app-tailscale-community ttyd adguardhome tailscale coreutils wget
git clone https://github.com/jerrykuku/luci-theme-argon.git package/luci-theme-argon
git -C package/luci-theme-argon checkout --detach "$ARGON_REV"
test "$(git -C package/luci-theme-argon rev-parse HEAD)" = "$ARGON_REV"
# Verify the prepared C-200 rootfs alongside its pre-strip package manifest.
python3 - <<'CAPTURE'
from pathlib import Path
mk = Path("include/image.mk")
data = mk.read_text()
anchor = "\t$(call package_manifest,$(mkfs_cur_target_dir),1) > $(mkfs_cur_target_dir).manifest"
ready = "\t$(call prepare_rootfs,$(mkfs_cur_target_dir),$(TOPDIR)/files)"
recipe = anchor + "\n" + ready
if data.count(anchor) != 1 or data.count(recipe) != 1:
    raise SystemExit("Unexpected rootfs preparation order")
verify = """\t@if [ -n "$(ROOTFS_ID/arista_c-200)" ] && [ "$*" = "$(ROOTFS_ID/arista_c-200)" ]; then \\
\t\tset -e; root="$(mkfs_cur_target_dir)"; \\
\t\tgrep -E '^ttyd - ' "$$root.manifest"; \\
\t\tif grep -Eq '^ttyd - 1[.]7[.]7-r1([[:space:]]|$$)' "$$root.manifest"; then echo "Unpatched ttyd"; exit 1; fi; \\
\t\tgrep -Fq 'package-manager-c200-{version}' "$$root/usr/share/luci/menu.d/luci-app-package-manager.json"; \\
\t\tgrep -Fq 'Update all' "$$root/www/luci-static/resources/view/package-manager-c200-{version}.js"; \\
\t\tgrep -Fq 'package-manager-c200-{version}' "$$root/usr/share/luci/menu.d/c200-software.json"; \\
\t\ttest -x "$$root/usr/share/c200-ota/apps"; \\
\t\tcp "$$root.manifest" "$(TOPDIR)/c200-rootfs.manifest"; \\
\tfi"""
mk.write_text(data.replace(recipe, recipe + "\n" + verify))
CAPTURE
# Only change the shipped ttyd default. Restored settings take precedence.
cfg="$ttyd_dir/files/ttyd.config"
grep -qx 'config ttyd' "$cfg"
sed -i '/^config ttyd$/a\    option enable 0' "$cfg"
grep -q 'option enable 0' "$cfg"
'''.replace('{version}', version) + f"""pm=feeds/luci/applications/luci-app-package-manager
view="$pm/htdocs/luci-static/resources/view"
menu="$pm/root/usr/share/luci/menu.d/luci-app-package-manager.json"
# Keep the custom view outside the APK file list, including after a stock APK replacement.
module=package-manager-c200-{version}
mkdir -p files/www/luci-static/resources/view files/usr/share/luci/menu.d
cp "$view/package-manager.js" "files/www/luci-static/resources/view/$module.js"
python3 {patcher} "files/www/luci-static/resources/view/$module.js" "$menu" files/usr/share/luci/menu.d/c200-software.json
""")
before('O=bin/targets/$TARGET/$PROFILE', r'''if ! grep -Fxq 'CONFIG_PACKAGE_luci-app-store=y' .config; then
    echo "Retrying iStore selection after dependency resolution"
    sed -i -e '/^CONFIG_PACKAGE_luci-app-store=/d' -e '/^# CONFIG_PACKAGE_luci-app-store is not set$/d' .config
    echo CONFIG_PACKAGE_luci-app-store=y >> .config
    make defconfig
fi
missing=0
for p in $REQUIRED; do
    grep -Fxq "CONFIG_PACKAGE_$p=y" .config || { echo "::error::Missing package selection: $p"; missing=1; }
done
if [ "$missing" != 0 ]; then
    grep -E 'PACKAGE_(luci-app-store|curl|tar|TAR_XZ|xz-utils|xz|libuci-lua|mount-utils|luci-lib-taskd)(=| )' .config || true
    grep -A20 'config PACKAGE_luci-app-store$' tmp/.config-package.in || true
    exit 1
fi''')

kept = [line for line in lines if not managed(line)]
for key, value in options.items():
    kept.append(f"# {key} is not set" if value == "n" else f"{key}={value}")
seed.write_text("\n".join(kept) + "\n")
script.write_text(source)
