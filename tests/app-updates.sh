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
let modal, notice, submitted, refresh, reload;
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
    E:(tag,attrs,children)=>({tag,attrs,children}),
    ui:{hideModal:()=>{modal=undefined},showModal:(title,items)=>{modal={title,items}},addNotification:(_,p)=>{notice=p.children[0]}},
    rpc:{declare:({method})=>names=>{
        assert.equal(method,'upgradeall');
        submitted=names;
        return new Promise(()=>{});
    }}
};
vm.runInNewContext(require('fs').readFileSync('scripts/update-all.js','utf8'),ctx);
function add(name, size) {
    packages.installed.pkgs[name]={version:1};
    packages.available.pkgs[name]={version:2, size};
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
reload=()=>{add('same',1);packages.available.pkgs.same.version=1};
await click();
assert.match(notice,/No updates found/);
const core = ['kernel','kmod-tun','base-files','busybox','libubus20261123','rpcd','luci-base','luci-app-package-manager','luci-theme-argon'];
calls.length=0;
reload=()=>Promise.resolve().then(()=>{
    for(const name of core) add(name,1e9);
    for(let i=1;i<=90;i++) add('pkg-'+i,1);
});
await click();
assert.deepEqual(calls,['update','download','parse']);
assert.equal(btn.disabled,false);
assert.equal(modal.title,'Update all (99)');
assert.match(JSON.stringify(modal.items),/luci-app-package-manager/);
assert.equal(submitted,undefined);
modal.items.at(-1).children.at(-1).attrs.click();
assert.deepEqual(submitted.split(' '),core.concat(Array.from({length:90},(_,i)=>'pkg-'+(i+1))).sort());
})().catch(err=>{console.error(err);process.exitCode=1});
JS
! grep -q 'appButton' ota/view.js
cd "$tmp"
export PATH="$tmp:$PATH"
printf '#!/bin/sh\nexit 0\n' > logger
sed "s|/tmp/ipkg.lock|$tmp/ipkg.lock|" root/usr/share/c200-ota/apps > updater
cat > apk <<'MOCK'
#!/bin/sh
set -eu
[ "$1" = upgrade ] && [ "$2" = --cache-max-age ] && [ "$3" = 1440 ] || exit 1
shift 3
[ "$#" -gt 0 ]
printf '%s\n' "$*" >> attempted
[ "$SCENARIO" != failure ]
MOCK
chmod +x apk logger
export SCENARIO
names="kernel kmod-tun base-files busybox libubus20261123 rpcd luci-base luci-app-package-manager luci-theme-argon $(seq 1 90 | sed 's/^/pkg-/' | paste -sd ' ')"
run() {
    SCENARIO=$1
    rc=0
    sh updater job "$4" || rc=$?
    test "$rc" = "$3"
    test "$(cut -d " " -f 1,2 apps.status)" = "job $2"
}
run invalid blocked 1 "--force"
run invalid blocked 1 "pkg-1 --force"
run empty blocked 1 ""
flock "$tmp/ipkg.lock" sh updater job "$names" && exit 1
grep -qx 'job busy' apps.status
test ! -f attempted
run failure failed 1 "$names"
run success done 0 "$names"
test "$(wc -l < attempted)" = 2
test "$(tail -1 attempted)" = "$names"
echo apps-ok
