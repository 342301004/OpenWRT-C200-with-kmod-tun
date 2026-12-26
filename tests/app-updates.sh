#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bash ota/install.sh "$tmp/root" 274 1 /dev/null
cd "$tmp"
export PATH="$tmp:$PATH"
printf '#!/bin/sh\nexit 0\n' > logger
printf '#!/bin/sh\necho "overlay 0 0 ${SPACE:-80000}"\n' > df
cat > apk <<'MOCK'
#!/bin/sh
set -eu
case "$1" in
update) [ "$SCENARIO" != offline ];;
list)
    test "$2" = --upgradable
    if [ "$SCENARIO" != current ] && [ ! -f installed ]; then
        case "$3" in tailscale|ttyd|kernel) echo "$3-2.0 [upgradable from 1.0]";; esac
    fi;;
upgrade)
    case "$2" in
        --help) echo '--preupgrade[=BOOL]'; exit 0;;
        --preupgrade=no) shift 2;;
        *) exit 1;;
    esac
    if [ "$1" = --simulate ]; then
        shift
        test "$*" = "tailscale ttyd"
        echo '(1/2) Upgrading tailscale (1 -> 2)'
        echo '(2/2) Upgrading ttyd (1 -> 2)'
        if [ "$SCENARIO" = unsafe ]; then echo '(3/3) Upgrading libc (1 -> 2)'; fi
        echo 'OK: 100 packages'
    else
        test "$*" = "tailscale ttyd"
        touch attempted
        [ "$SCENARIO" != failure ] || exit 1
        touch installed
    fi;;
*) exit 1;;
esac
MOCK
chmod +x apk df logger
export SCENARIO
run() {
    SCENARIO=$1
    rc=0
    root/usr/share/c200-ota/apps || rc=$?
    test "$rc" = "$3"
    grep -qx "$2" apps.status
}
run offline feeds 1
run current current 0
run unsafe blocked 1
SPACE=100 run small space 1
test ! -f attempted
run failure failed 1
test -f attempted
run ok done 0
test -f installed
grep -qx 'tailscale ttyd' apps.names
echo apps-ok
