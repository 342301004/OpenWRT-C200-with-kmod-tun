#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bash ota/install.sh "$tmp/root" 274 1 /dev/null
# Exercise the actual view generator, including its policy and backup route.
export C200_VIEW="$tmp/package-manager-c200-test.js"
printf '%s\n' 'return view.extend({buttons: [' "handleConfig('Configure %s')" ']});' > "$C200_VIEW"
echo '{"admin/system/package-manager":{"action":{"type":"view","path":"package-manager"},"depends":{"acl":["software"]}}}' > "$tmp/menu"
python3 scripts/software.py "$C200_VIEW" "$tmp/menu" "$tmp/backup"
grep -q package-manager-c200-test "$tmp/backup"
node --check "$C200_VIEW"
node --check ota/view.js
node --check scripts/update-all.js
node <<'JS'
const assert = require('node:assert/strict');
const vm = require('node:vm');
const packages = { installed: {pkgs:{}}, available: {pkgs:{}} };
let modal, notice, submitted, refresh, reload, timer, polls=0, starts=0;
const calls = [];
const data = [[], 'available', 'installed'];
const ctx = {
    fs:{exec_direct:(path,argv,type)=>{
        assert.equal(path,'/usr/libexec/package-manager-call');
        assert.equal(argv.join(' '),'update');
        assert.equal(type,'json');
        calls.push('update');
        return refresh();
    }},
    downloadLists:()=>{calls.push('download');return data},
    updateLists:d=>{assert.equal(d,data);calls.push('parse');return reload()},
    packages, isReadonlyView:false, isPkgInstalled:()=>true, compareVersion:(a,b)=>a-b,
    document:{documentElement:{lang:'en'}, createTextNode:s=>s}, _:s=>s,
    E:(tag,attrs,children)=>({tag,attrs,children,checked:!!attrs?.checked}),
    ui:{hideModal:()=>{modal=undefined},showModal:(title,items)=>{modal={title,items}},addNotification:(_,p)=>{notice=p.children[0]}},
    window:{setTimeout:fn=>{timer=fn}},
    rpc:{declare:({method})=>(names,policy)=>{
        if(method==='cancelreboot'){assert.equal(names,'job');return Promise.resolve({cancelled:true})}
        if (method==='progress') return ++polls===1
            ? Promise.reject(new Error('rpcd offline'))
            : Promise.resolve(polls===2 ? {state:'job countdown 30',skipped:'htop',busy:true} : {state:'job cancelled',busy:false});
        starts++;
        assert.equal(method,'upgradeall');
        assert.equal(policy,'reboot');submitted=names;
        return Promise.resolve({id:'job'});
    }}
};
const generated = require('fs').readFileSync(process.env.C200_VIEW,'utf8');
vm.runInNewContext(generated.split('return view.extend({')[0],ctx);
function add(name) {
    packages.installed.pkgs[name]={version:1};
    packages.available.pkgs[name]={version:2};
}
(async () => {
const btn = {};
const click = () => ctx.c200UpdateAll({currentTarget:btn});
refresh=()=>({code:1,stderr:'feed unavailable'});
const first=click();
assert.equal(btn.disabled,true);
click();
await first;
assert.deepEqual(calls,['update']);
assert.match(notice,/feed unavailable/);
assert.equal(btn.disabled,false);
assert.equal(modal,undefined);
refresh=()=>({code:0});
reload=()=>Promise.reject(new Error('parse failure'));
await click();
assert.match(notice,/parse failure/);
assert.equal(submitted,undefined);
reload=()=>{add('same');packages.available.pkgs.same.version=1};
await click();
assert.match(notice,/No updates found/);
const core = ['kernel','kmod-tun','base-files','busybox','libubus20261123','rpcd','luci-base','luci-app-package-manager','luci-theme-argon'];
calls.length=0;
reload=()=>Promise.resolve().then(()=>{
    for(const name of core) add(name);
    for(let i=1;i<=90;i++) add('pkg-'+i);
    add('wpad-mbedtls'); add('netifd');
});
await click();
assert.deepEqual(calls,['update','download','parse']);
assert.equal(btn.disabled,false);
assert.equal(modal,undefined);
assert.match(notice,/firmware OTA/);
add('adguardhome'); add('htop'); add('tailscale'); add('ttyd');
await click();
assert.equal(modal.title,'Update all (2)');
assert.doesNotMatch(JSON.stringify(modal.items),/luci-app-package-manager/);
assert.equal(submitted,undefined);
modal.items.at(-1).children.at(-1).attrs.click();
assert.equal(submitted,'adguardhome htop');
ctx.updateLists=()=>Promise.resolve();
await Promise.resolve();
timer();
await Promise.resolve();
timer();
await Promise.resolve();
assert.equal(modal.title,'Update finished');
assert.match(modal.items[0].textContent,/30.*Skipped: htop/);
modal.items[1].attrs.click();
await Promise.resolve();
assert.equal(modal.items[1].textContent,'Reboot cancelled');
timer();
await Promise.resolve();
assert.equal(starts,1);
assert.equal(polls,3);
assert.equal(btn.disabled,false);
assert.match(notice,/cancelled/);
})().catch(err=>{console.error(err);process.exitCode=1});
JS
! grep -q 'appButton' ota/view.js
cd "$tmp"
export PATH="$tmp:$PATH"
printf '#!/bin/sh\nexit 0\n' > logger
mkdir lock
test -x root/etc/rc.d/S18c200-app-guard
sed "s|/tmp/ipkg.lock|$tmp/ipkg.lock|;s|/sbin/reboot|$tmp/reboot|;s|/usr/share/c200-ota/app-guard|$tmp/guard|" root/usr/share/c200-ota/apps > updater
sed "s|^etc=/etc$|etc=$tmp/root/etc|;s|=/usr/share/|=$tmp/root/usr/share/|" root/usr/share/c200-ota/app-guard > guard
chmod +x guard
cfg=root/etc/config
base=root/etc/c200-app-backup
for f in network wireless firewall dhcp tailscale adguardhome; do echo original > "$cfg/$f"; done
yaml=root/etc/adguardhome/adguardhome.yaml
mkdir -p "${yaml%/*}"
echo 'schema_version: 29' > "$yaml"
chmod 640 "$yaml"
cat > uci <<'MOCK'
#!/bin/sh
case "$*" in
    *' get adguardhome.config.config_file') echo "${AGH_FILE:-/etc/adguardhome/adguardhome.yaml}";;
    *' get adguardhome.config.config') echo "${LEGACY:-}";;
    *'get network.lan.proto') echo dhcp;;
    *) test "$SCENARIO" != invalidconfig;;
esac
MOCK
printf '#!/bin/sh\necho "type AP"\n' > iw
cat > ip <<'MOCK'
#!/bin/sh
case "$*" in
    *br-lan) echo "inet ${UPLINK:-10.1.10.163/24} scope global";;
    *br-wifi) echo "inet ${WIFI:-192.168.50.1/24} scope global";;
    *tailscale0) echo 'inet 100.114.40.0/32 scope global';;
esac
MOCK
printf '#!/bin/sh\n[ "$1" != "$DOWN" ]\n' > pidof
chmod +x uci iw ip pidof
sed "s|/tmp/c200-ota|$tmp|g" root/usr/libexec/rpcd/c200ota > rpc
grep -Fq "$tmp/reboot ||" updater
if grep -q /sbin/reboot updater; then exit 1; fi
cat > apk <<'MOCK'
#!/bin/sh
set -eu
[ "$1" != info ] || exit 0
[ "$1 $2 $3 $4" = "fix --upgrade --cache-max-age 1440" ]
shift 4
if [ "$1" = --simulate ]; then
    shift
    simulated=yes
    case "$SCENARIO:$*" in
        partial:htop) echo '(1/2) Installing libc (2)';;
        joint:*" "*) echo '(1/2) Upgrading netifd (1 -> 2)';;
        duplicate:*" "*) echo '(1/2) Upgrading htop (1 -> 2)'; echo '(2/2) Upgrading htop (1 -> 2)'; echo 'OK: done'; exit 0;;
    esac
    case "$SCENARIO" in
        fakehook) echo 'Restarting AdGuard Home...';;
        dependency) echo '(1/2) Installing libubus (1)' ;;
        changed) [ ! -e apps.recheck ] || echo 'unexpected';;
        unchanged) echo 'OK: no changes'; exit 0;;
    esac
else
    [ "$SCENARIO" != unexpected ] || echo unexpected
    echo "$*" >> attempted
    echo wrong > root/etc/config/network
    rm -f root/etc/config/wireless root/etc/config/adguardhome
    : > root/etc/adguardhome/adguardhome.yaml
fi
n=0
for pkg do
    n=$((n + 1))
    printf '(%2d/%d) Upgrading %s (1 -> 2)\n' "$n" "$#" "$pkg"
    if [ -z "${simulated:-}" ] && [ "$pkg" = adguardhome ]; then
        echo 'Executing adguardhome-1.0.3-r1.post-upgrade'
        echo 'Restarting AdGuard Home...'
    fi
done
echo 'OK: 240 packages'
[ "$SCENARIO" != failure ] || [ ! -f attempted ]
MOCK
cat > sleep <<'MOCK'
#!/bin/sh
set -eu
test "$1" = 1
cat apps.status >> ticks
if [ "$SCENARIO" = cancel ] && grep -qx 'abc countdown 1' apps.status; then
    echo '{}' | sh rpc call cancelreboot > cancelled
fi
MOCK
printf '#!/bin/sh\necho abc\n' > jsonfilter
printf '#!/bin/sh\necho reboot >> reboots\n[ "$SCENARIO" != broken ]\n' > reboot
printf '#!/bin/sh\nexit 0\n' > sync
chmod +x apk logger sleep jsonfilter reboot sync
export SCENARIO
names=adguardhome
run() {
    SCENARIO=$1
    rc=0
    : > ticks
    sh updater abc "$4" "${5:-reboot}" || rc=$?
    test "$rc" = "$3"
    test "$(cat apps.status)" = "abc $2"
}
run invalid blocked 1 "--force"
run invalid blocked 1 "pkg-1 --force"
for f in wpad-mbedtls hostapd kernel netifd tailscale luci-base rpcd kmod-tun; do
    run invalid blocked 1 "adguardhome $f"
done
run invalid blocked 1 'adguardhome adguardhome'
run invalid blocked 1 'htop *'
run joint blocked 1 'adguardhome htop'
run duplicate blocked 1 'adguardhome htop'
run dependency blocked 1 "$names"
run fakehook blocked 1 "$names"
run invalidconfig backup_failed 1 "$names"
AGH_FILE=/etc/shadow run unsafe backup_failed 1 "$names"
mv "$yaml" "$yaml.orig"
run missing backup_failed 1 "$names"
ln -s adguardhome.yaml.orig "$yaml"
run symlink backup_failed 1 "$names"
rm "$yaml"
DOWN=AdGuardHome ./guard save
test ! -e "$base/current/AdGuardHome.yaml"
mv "$yaml.orig" root/etc/adguardhome.yaml
LEGACY=/etc/adguardhome.yaml ./guard save
rm root/etc/adguardhome.yaml
LEGACY=/etc/adguardhome.yaml ./guard verify
mv root/etc/adguardhome.yaml "$yaml"
rm -f apps.recheck
run changed blocked 1 "$names"
run empty blocked 1 ""
flock "$tmp/ipkg.lock" sh updater job "$names" && exit 1
grep -qx 'job busy' apps.status
test ! -f attempted
run failure failed 1 "$names"
grep -qx original "$cfg/network"
grep -qx original "$cfg/wireless"
grep -qx original "$cfg/adguardhome"
grep -qx 'schema_version: 29' "$yaml"
test "$(stat -c %a "$yaml")" = 640
grep -qx '192.168.50.1/24' "$base/current/br-wifi"
test "$(stat -c %a "$base")" = 700
run manual done 0 "$names" manual
test "$(wc -l < attempted)" = 2
test "$(tail -1 attempted)" = "$names"
run unchanged unchanged 0 "$names"
test ! -s ticks
run multi done 0 'adguardhome htop nano' manual
test "$(tail -1 attempted)" = 'adguardhome htop nano'
run partial done 0 'adguardhome htop' manual
test "$(tail -1 attempted)" = adguardhome
grep -qx htop apps.skipped
run unexpected failed 1 'htop'
test ! -s ticks
run cancel cancelled 0 "$names"
grep -q '"cancelled":true' cancelled
test ! -f reboots
run success rebooting 0 "$names"
test "$(wc -l < ticks)" = 30
test "$(head -1 ticks)" = 'abc countdown 30'
test "$(tail -1 ticks)" = 'abc countdown 1'
test "$(wc -l < reboots)" = 1
if echo '{}' | sh rpc call cancelreboot 2>/dev/null; then exit 1; fi
test -f "$base/pending"
./guard clear
run broken reboot_failed 1 "$names"
test "$(wc -l < reboots)" = 2
test ! -e "$base/pending"
boot_check() {
    ./guard arm
    ./guard boot
    for n in $(seq 1 40); do
        [ ! -s "$base/health" ] || break
        /bin/sleep 0.1
    done
    test ! -e "$base/pending"
    test -s "$base/health"
}
rm "$cfg/network" "$yaml"
echo edited > "$cfg/wireless"
printf '#!/bin/sh\nexit 0\n' > sleep
printf '#!/bin/sh\necho session\n' > ubus
chmod +x ubus
UPLINK=10.1.10.198/24 boot_check
grep -qx original "$cfg/network"
grep -qx edited "$cfg/wireless"
grep -qx 'schema_version: 29' "$yaml"
grep -q 'OK' "$base/health"
echo 'schema_version: 30' > "$yaml"
WIFI=192.168.99.1/24 DOWN=AdGuardHome boot_check
grep -qx 'schema_version: 30' "$yaml"
grep -q 'br-wifi' "$base/health"
grep -q 'AdGuardHome' "$base/health"
./guard arm
echo changed-version > root/usr/share/c200-ota/version
rm "$cfg/network"
if ./guard boot; then exit 1; fi
test ! -e "$cfg/network"
test ! -e "$base/pending"
# Check the RPC boundary without starting a real daemon.
cat > jsonfilter <<'MOCK'
#!/bin/sh
case "$*" in
    *@.policy) echo "$POLICY";;
    *@.ubus_rpc_session) echo abc;;
    *@.access) cat;;
    *@.names) echo adguardhome;;
esac
MOCK
printf '#!/bin/sh\necho "$ALLOW"\n' > ubus
printf '#!/bin/sh\necho "$*" > launched\n' > start-stop-daemon
chmod +x ubus start-stop-daemon
rmdir lock
export POLICY=reboot ALLOW=false
if echo '{}' | sh rpc call upgradeall; then exit 1; fi
test ! -f launched
ALLOW=true
echo '{}' | sh rpc call upgradeall
grep -q ' adguardhome reboot$' launched
POLICY=''
ALLOW=false
echo '{}' | sh rpc call upgradeall
grep -q ' adguardhome manual$' launched
echo apps-ok
