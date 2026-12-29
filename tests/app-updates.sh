#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bash ota/install.sh "$tmp/root" 274 1 /dev/null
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
            : Promise.resolve(polls===2 ? {state:'job countdown 30',busy:true} : {state:'job cancelled',busy:false});
        starts++;
        assert.equal(method,'upgradeall');
        assert.equal(policy,'reboot');submitted=names;
        return Promise.resolve({id:'job'});
    }}
};
vm.runInNewContext(require('fs').readFileSync('scripts/update-all.js','utf8'),ctx);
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
});
await click();
assert.deepEqual(calls,['update','download','parse']);
assert.equal(btn.disabled,false);
assert.equal(modal.title,'Update all (99)');
assert.match(JSON.stringify(modal.items),/luci-app-package-manager/);
assert.equal(submitted,undefined);
modal.items.at(-1).children.at(-1).attrs.click();
assert.deepEqual(submitted.split(' '),core.concat(Array.from({length:90},(_,i)=>'pkg-'+(i+1))).sort());
ctx.updateLists=()=>Promise.resolve();
await Promise.resolve();
timer();
await Promise.resolve();
timer();
await Promise.resolve();
assert.equal(modal.title,'Update finished');
assert.match(modal.items[0].textContent,/30/);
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
sed "s|/tmp/ipkg.lock|$tmp/ipkg.lock|;s|/sbin/reboot|$tmp/reboot|;s|/usr/share/luci/menu.d/|$tmp/|g;s|/www/luci-static/resources/view/|$tmp/|;s|/tmp/luci-indexcache|$tmp/luci-indexcache|" root/usr/share/c200-ota/apps > updater
sed "s|/tmp/c200-ota|$tmp|g" root/usr/libexec/rpcd/c200ota > rpc
grep -Fxq "$tmp/reboot || stop reboot_failed" updater
if grep -q /sbin/reboot updater; then exit 1; fi
cat > apk <<'MOCK'
#!/bin/sh
set -eu
[ "$1" = upgrade ] && [ "$2" = --cache-max-age ] && [ "$3" = 1440 ] || exit 1
shift 3
[ "$#" -gt 0 ]
printf '%s\n' "$*" >> attempted
[ "$SCENARIO" = unchanged ] || echo '( 1/97) Upgrading tailscale (1 -> 2)'
[ "$SCENARIO" != failure ]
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
names="kernel kmod-tun base-files busybox libubus20261123 rpcd luci-base luci-app-package-manager luci-theme-argon $(seq 1 90 | sed 's/^/pkg-/' | paste -sd ' ')"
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
run empty blocked 1 ""
flock "$tmp/ipkg.lock" sh updater job "$names" && exit 1
grep -qx 'job busy' apps.status
test ! -f attempted
run failure failed 1 "$names"
menu=luci-app-package-manager.json
view=package-manager-c200-123456789abc
echo '{"admin/system/package-manager":{"action":{"path":"package-manager"},"depends":{"acl":["keep"]}}}' > "$menu"
echo "{\"path\":\"$view\"}" > c200-software.json
touch "$view.js" luci-indexcache.test
run manual done 0 "$names" manual
node -e 'const a=require("./luci-app-package-manager.json")["admin/system/package-manager"];if(a.action.path!==process.argv[1]||a.depends.acl[0]!=="keep")process.exit(1)' "$view"
test ! -e luci-indexcache.test
sed -i "s/$view/other-custom-view/" "$menu"
test "$(wc -l < attempted)" = 2
test "$(tail -1 attempted)" = "$names"
run unchanged unchanged 0 "$names"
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
run broken reboot_failed 1 "$names"
test "$(wc -l < reboots)" = 2
grep -q 'other-custom-view' "$menu"
# Check the RPC boundary without starting a real daemon.
cat > jsonfilter <<'MOCK'
#!/bin/sh
case "$*" in
    *@.policy) echo "$POLICY";;
    *@.ubus_rpc_session) echo abc;;
    *@.access) cat;;
    *@.names) echo tailscale;;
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
grep -q ' tailscale reboot$' launched
POLICY=''
ALLOW=false
echo '{}' | sh rpc call upgradeall
grep -q ' tailscale manual$' launched
echo apps-ok
