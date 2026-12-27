#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bash ota/install.sh "$tmp/root" 274 1 /dev/null
node --check ota/view.js
node --check scripts/update-all.js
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
run extra blocked 1 "$names"
run invalid blocked 1 "--force"
run kernel blocked 1 "kernel"
run empty blocked 1 ""
SPACE=100 run small space 1 "$names"
test ! -f attempted
run failure failed 1 "$names"
run success done 0 "$names"
test "$(wc -l < attempted)" = 2
test "$(tail -1 attempted)" = "$names"
echo apps-ok
