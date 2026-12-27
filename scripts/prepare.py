"""Adapt a checked-out upstream Arista port for the C-200 firmware."""
import os
import shlex
from pathlib import Path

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
before('# 6. configure and build', r'''test "$(git -C feeds/istore rev-parse HEAD)" = "$STORE_REV"
./scripts/feeds install -p istore luci-app-store luci-lib-taskd luci-lib-xterm taskd
./scripts/feeds install xz tar luci-compat luci-app-ttyd luci-app-adguardhome luci-app-tailscale-community ttyd adguardhome tailscale coreutils wget
git clone https://github.com/jerrykuku/luci-theme-argon.git package/luci-theme-argon
git -C package/luci-theme-argon checkout --detach "$ARGON_REV"
test "$(git -C package/luci-theme-argon rev-parse HEAD)" = "$ARGON_REV"
# Record the exact per-device package list before OpenWrt strips package metadata.
python3 - <<'CAPTURE'
from pathlib import Path
mk = Path("include/image.mk")
data = mk.read_text()
anchor = "\t$(call package_manifest,$(mkfs_cur_target_dir),1) > $(mkfs_cur_target_dir).manifest"
if data.count(anchor) != 1:
    raise SystemExit("Unexpected per-device manifest recipe in include/image.mk")
copy = '\t@if [ -n "$(ROOTFS_ID/arista_c-200)" ] && [ "$*" = "$(ROOTFS_ID/arista_c-200)" ]; then cp "$(mkfs_cur_target_dir).manifest" "$(TOPDIR)/c200-rootfs.manifest"; fi'
mk.write_text(data.replace(anchor, anchor + "\n" + copy))
CAPTURE
# Only change the shipped ttyd default. Restored settings take precedence.
cfg=feeds/packages/utils/ttyd/files/ttyd.config
grep -qx 'config ttyd' "$cfg"
sed -i '/^config ttyd$/a\    option enable 0' "$cfg"
grep -q 'option enable 0' "$cfg"
''')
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

# Run after feeds are installed and before the package gets compiled.
patcher = shlex.quote(str(Path(__file__).resolve().with_name("software.py")))
before('# 6. configure and build',
       f"python3 {patcher} feeds/luci/applications/luci-app-package-manager/htdocs/luci-static/resources/view/package-manager.js || exit 1")

kept = [line for line in lines if not managed(line)]
for key, value in options.items():
    kept.append(f"# {key} is not set" if value == "n" else f"{key}={value}")
seed.write_text("\n".join(kept) + "\n")
script.write_text(source)
