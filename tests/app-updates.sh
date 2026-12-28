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
let modal, notice, submitted;
const ctx = {
    packages, isReadonlyView:false, isPkgInstalled:()=>true, compareVersion:(a,b)=>a-b,
    document:{documentElement:{lang:'en'}, createTextNode:s=>s}, _:s=>s,
    E:(tag,attrs,children)=>({tag,attrs,children}),
    ui:{showModal:(title,items)=>{modal={title,items}},addNotification:(_,p)=>{notice=p.children[0]}},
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
add('kernel', 1e9);
add('kmod-tun', 1e9);
vm.runInNewContext('c200Free = 10000000',ctx);
ctx.c200UpdateAll({currentTarget:{}});
assert.match(notice,/firmware OTA/);
assert.equal(modal,undefined);
assert.equal(submitted,undefined);
for(let i=1;i<=99;i++) add('pkg-'+i,1);
ctx.c200UpdateAll({currentTarget:{}});
assert.equal(modal.title,'Update all (99)');
assert.match(JSON.stringify(modal.items),/kernel, kmod-tun/);
assert.equal(submitted,undefined);
modal.items.at(-1).children.at(-1).attrs.click();
assert.deepEqual(submitted.split(' '),Array.from({length:99},(_,i)=>'pkg-'+(i+1)).sort());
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
    n=$#
    i=0
    for pkg do
        i=$((i+1))
        printf '(%2d/%d) Upgrading %s (1 -> 2)\n' "$i" "$n" "$pkg"
    done
    case "$SCENARIO" in
        conflict) exit 1;;
        unsafe) echo '(100/100) Removing libc';;
        indirect) echo '(100/100) Upgrading kernel (1 -> 2)';;
        extra) echo '(100/100) Upgrading other (1 -> 2)';;
    esac
    echo 'OK: 100 packages'
else
    test "$#" = 99
    echo "$*" >> attempted
    [ "$SCENARIO" != failure ]
fi
MOCK
chmod +x apk df logger
export SCENARIO
names=$(seq 1 99 | sed 's/^/pkg-/' | paste -sd ' ')
run() {
    SCENARIO=$1
    rc=0
    sh updater job "$4" || rc=$?
    test "$rc" = "$3"
    grep -qx "job $2" apps.status
}
run conflict blocked 1 "$names"
run unsafe blocked 1 "$names"
run indirect blocked 1 "$names"
run extra blocked 1 "$names"
run invalid blocked 1 "--force"
run kernel protected 1 "kernel"
test ! -f apps.plan
run module protected 1 "pkg-1 kmod-tun"
run empty blocked 1 ""
SPACE=100 run small space 1 "$names"
test ! -f attempted
run failure failed 1 "$names"
run success done 0 "$names"
test "$(wc -l < attempted)" = 2
test "$(tail -1 attempted)" = "$names"
echo apps-ok
