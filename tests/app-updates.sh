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
vm.runInNewContext('c200Free = 10000000',ctx);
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
const policy = require('fs').readFileSync('ota/apps','utf8').match(/ +([^ ]+)\) echo "Firmware OTA required:/)[1];
reload=()=>{for(const pattern of policy.split('|')) add(pattern.replace('*','example'),1e9)};

await click();
assert.match(notice,/firmware OTA/);
assert.equal(modal,undefined);
assert.equal(submitted,undefined);
calls.length=0;
reload=()=>Promise.resolve().then(()=>{
    for(let i=1;i<=99;i++) add('pkg-'+i,1);
});
await click();
assert.deepEqual(calls,['update','download','parse']);
assert.equal(btn.disabled,false);
assert.equal(modal.title,'Update all (99)');
assert.match(JSON.stringify(modal.items),/luci-app-package-manager/);
assert.equal(submitted,undefined);
modal.items.at(-1).children.at(-1).attrs.click();
assert.deepEqual(submitted.split(' '),Array.from({length:99},(_,i)=>'pkg-'+(i+1)).sort());
})().catch(err=>{console.error(err);process.exitCode=1});
JS
! grep -q 'appButton' ota/view.js
cd "$tmp"
export PATH="$tmp:$PATH"
printf '#!/bin/sh\nexit 0\n' > logger
printf '#!/bin/sh\necho "overlay 0 0 ${SPACE:-80000}"\n' > df
sed "s|/tmp/ipkg.lock|$tmp/ipkg.lock|" root/usr/share/c200-ota/apps > updater
cat > apk <<'MOCK'
#!/bin/sh
set -eu
test "$1" = upgrade && test "$2" = --cache-max-age || exit 1
shift 3
if [ "$1" = --simulate ]; then
    shift
    case "$SCENARIO" in
        none) echo 'OK: 100 packages'; exit 0;;
        omitted|changed)
            if [ "$1" = omitted ]; then shift
            elif [ "$SCENARIO" = changed ]; then echo '(1/1) Removing libc'; exit 0
            fi
            SCENARIO=ordinary;;
    esac
    n=$#
    case "$SCENARIO" in unrelated) n=$((n+1));; esac
    i=0
    for pkg do
        i=$((i+1))
        if [ "$i" = 6 ] && [ "$n" -gt "$#" ]; then
            printf '( 6/%d) Installing libubus20261123 (2026.11.23~faa929a7-r1)\n' "$n"
            i=7
        fi
        v=2
        printf '(%2d/%d) Upgrading %s (1 -> %s)\n' "$i" "$n" "$pkg" "$v"
    done
    case "$SCENARIO" in
        kmod) echo '(100/100) Installing kmod-tun (1)';;
        downgrade) echo '(100/100) Downgrading libc (2 -> 1)';;
        conflict) exit 1;;
        unsafe) echo '(100/100) Removing libc';;
        indirect) echo '(100/100) Upgrading kernel (1 -> 2)';;
        replace) echo '(100/100) Upgrading luci-app-package-manager (1 -> 2)';;
        extra) echo '(100/100) Upgrading other (1 -> 2)';;
    esac
    echo 'OK: 100 packages'
else
    test "$#" = 99
    echo "$*" >> attempted
    case "$SCENARIO" in recover|unavailable) rm running-rpcd;; esac
    [ "$SCENARIO" != failure ]
fi
MOCK
printf '#!/bin/sh\ntest -f "running-$1"\n' > pidof
printf '#!/bin/sh\necho started >> recovered\ntouch running-rpcd\n' > rpcd
sed -i "s|/etc/init.d/|$tmp/|g" updater
chmod +x apk df logger pidof rpcd
export SCENARIO
names=$(seq 1 99 | sed 's/^/pkg-/' | paste -sd ' ')
run() {
    SCENARIO=$1
    rc=0
    sh updater job "$4" || rc=$?
    test "$rc" = "$3"
    test "$(cut -d " " -f 1,2 apps.status)" = "job $2"
}
run conflict simulation 1 "$names"
run unsafe blocked 1 "$names"
run indirect blocked 1 "$names"
run extra blocked 1 "$names"
run invalid blocked 1 "--force"
run kernel protected 1 "kernel"
test ! -f apps.plan
run module protected 1 "pkg-1 kmod-tun"
run empty blocked 1 ""
SPACE=100 run small space 1 "$names"
for pkg in luci-app-package-manager luci-base libubus20261123 ubus rpcd uhttpd busybox dropbear base-files procd firewall4 tailscale ttyd; do
    run protected protected 1 "pkg-1 $pkg"
    test ! -f apps.plan
done
run replace blocked 1 "$names"
run unrelated blocked 1 "$names"
run kmod blocked 1 "$names"
run downgrade blocked 1 "$names"
grep -qx 'job blocked libc' apps.status
run none unchanged 0 "one two"
grep -qx 'job unchanged one two' apps.status
run changed changed 1 "omitted $names"
test ! -f attempted
run omitted done 0 "omitted $names"
grep -qx 'job done omitted' apps.status
test "$(cat attempted)" = "$names"
cmp apps.plan apps.recheck
rm attempted
run failure failed 1 "$names"
run success done 0 "$names"
test "$(wc -l < attempted)" = 2
test "$(tail -1 attempted)" = "$names"
test ! -f recovered
touch running-rpcd
run recover done 0 "$names"
test "$(cat recovered)" = started
test -f running-rpcd
printf "#!/bin/sh\nexit 1\n" > rpcd
run unavailable management 1 "$names"
grep -q "rpcd is still unavailable" apps.log
echo apps-ok
