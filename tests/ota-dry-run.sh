#!/usr/bin/env bash
# Offline dry run. Requires Python 3 + PyYAML, ssh-keygen and OpenSSL.
set -eu
cd "$(dirname "$0")/.."
export GITHUB_REF=refs/heads/main
(
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
bash ota/install.sh "$d/stage" 274 1 /dev/null
sed "s|^list=.*|list=$d/list|" "$d/stage/etc/uci-defaults/99-c200-apk" > "$d/fix"
sh "$d/fix"
url=https://downloads.openwrt.org/snapshots/packages/aarch64_cortex-a53/istore/packages.adb
printf '%s\n' "$url" "#$url" "${url/istore/base}" "${url/istore/luci}" "${url/downloads.openwrt.org/private.example}" > "$d/list"
sed '1s/^/# /' "$d/list" > "$d/expected"
sh "$d/fix"
sh "$d/fix"
cmp "$d/expected" "$d/list"
grep -q "option channel 'stable'" "$d/stage/etc/config/c200ota"
GITHUB_REF=refs/heads/test bash ota/install.sh "$d/test" 274 2 /dev/null
grep -qx test "$d/test/usr/share/c200-ota/channel"
echo feed-ok
)
set -e
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export t
python3 - <<'PY'
import os,yaml,subprocess
from pathlib import Path
j=yaml.safe_load(open('.github/workflows/c200.yml'))['jobs']
for job in j.values():
 for a in job['steps']:
  if 'run' not in a:continue
  if a.get('shell')=='python':compile(a['run'],'test','exec')
  else:subprocess.run(['bash','-n'],input=a['run'],text=True,check=True)
p=Path(os.environ['t'])
(p/'sign').write_text(j['publish']['steps'][1]['run'])
(p/'publish').write_text(j['publish']['steps'][2]['run'])
(p/'key').write_text(j['check']['steps'][0]['run'])
s=Path('ota/client').read_text().replace('/tmp/c200-ota',str(p)+'/cache').replace('/usr/share/c200-ota',str(p)).replace('/tmp/sysinfo/board_name',str(p)+'/board').replace('/etc/c200-ota-backup.tgz',str(p)+'/backup').replace('/etc/c200-ota-backup','BAD')
s=s[:s.index('get() {')]+'''get() { echo "$1" >> "$t/urls"; cp "$t/result/${1##*/}" "$2"; }
logger() { :; }
uci() {
 case "$1" in
 -q) cat "$t/${3##*.}" 2>/dev/null;;
 set) name=${2%=*}; echo "${2#*=}" > "$t/${name##*.}";;
 commit) :;;
 esac
}
df() { echo "fs 0 0 120000"; }
sysupgrade() {
 case "$1" in
 -T) test ! -f "$t/reject";;
 -b) test ! -f "$t/nobackup" && tar -czf "$2" -C "$t" board;;
 -l) echo etc/c200-ota-backup.tgz;;
 *) touch "$t/flashed";;
 esac
}
'''+s[s.index('verify() {'):]
(p/'mock').write_text(s)
PY
export IMAGE_BASE=openwrt-qualcommax-ipq60xx-arista_c-200
cd "$t"
ssh-keygen -q -t ecdsa -b 256 -m PEM -N '' -f testkey
export KEY="$(cat testkey)" GITHUB_OUTPUT=output BUILD_KEY=C200-274-123 GITHUB_RUN_ID=51241643627
bash key
export PUBLIC_KEY=$(cut -d= -f2- output)
mkdir result
echo test > result/openwrt-qualcommax-ipq60xx-arista_c-200-squashfs-sysupgrade.bin
(cd result && sha256sum *.bin > SHA256SUMS)
echo tampered >> result/*.bin
if bash sign; then exit 1; fi
echo test > result/*.bin
bash sign
echo 'arista,c-200' > board
echo '274 51241643626' > version
cp result/ota.txt good
cat good >> result/ota.txt
openssl dgst -sha256 -sign testkey -out result/ota.sig result/ota.txt
if sh mock prepare; then exit 1; fi
grep -q '清单格式错误' cache/status
bash sign
sh mock daily
test ! -e flashed && test ! -e cache/ready || exit 1
sh mock prepare
sh mock check
test -s cache/ready
mv result/ota.sig saved.sig
if sh mock check; then exit 1; fi
test -s cache/ready && cmp cache/ota.sig saved.sig || exit 1
mv saved.sig result/ota.sig
echo corrupt >> cache/image.bin
sh mock prepare
cmp cache/image.bin result/*.bin
touch reject
if sh mock apply 51241643627; then exit 1; fi
rm reject
touch nobackup
if sh mock apply 51241643627; then exit 1; fi
rm nobackup
test ! -e flashed
sh mock apply 51241643627
test -e flashed
echo '274 51241643627' > version
sh mock prepare
test ! -e cache/ready
echo forged >> result/ota.txt
if sh mock prepare; then exit 1; fi
echo '274 51241643626' > version
bash sign
sh mock prepare
grep -q '/latest/download/ota.txt$' urls
sh mock auto
sh mock test
test ! -e cache/ready
grep -qx manual mode
if sh mock auto; then exit 1; fi
if sh mock prepare; then exit 1; fi
grep -q '/download/c200-test/ota.txt$' urls
grep -q '机型或清单错误' cache/status
export GITHUB_REF=refs/heads/test
bash sign
rm -f flashed
echo auto > mode
sh mock daily
test ! -e flashed
sh mock prepare
grep -q '/download/c200-test-51241643627/' urls
sh mock apply 51241643627
test -e flashed
sh mock prepare
sh mock stable
test ! -e cache/ready
grep -qx manual mode
if sh mock prepare; then exit 1; fi
grep -q '机型或清单错误' cache/status
export GITHUB_REF=refs/heads/main GITHUB_SHA=mock
bash sign
echo '274 51241643628' > version
sh mock prepare
test ! -e cache/ready
grep -q '当前已是最新版本' cache/status
gh() { echo "$*" >> "$t/published"; }
export -f gh
bash publish
grep -q 'release create c200-51241643627 --target mock --latest ' published
GITHUB_REF=refs/heads/test bash publish
grep -q 'release create c200-test-51241643627 --target mock --prerelease --latest=false' published
grep -q 'release upload c200-test ota.txt ota.sig' published
echo tests-ok
