"""Build a firmware-owned Software view and a hidden backup route."""
from pathlib import Path
import json
import sys

view = Path(sys.argv[1])
source = view.read_text()
lines = source.splitlines(keepends=True)
anchors = [i for i, s in enumerate(lines) if "handleConfig" in s and "Configure %s" in s]
if len(anchors) != 1 or source.count("return view.extend({") != 1 or "c200UpdateAll" in source:
    raise SystemExit("Unexpected LuCI package-manager layout")
i = anchors[0]
lines[i] = lines[i].rstrip().rstrip(",") + ", ' ',\n" + (
    "\t\t\t\t\t\tL.hasSystemFeature('apk') ? E('button', { type: 'button', "
    "class: 'btn cbi-button-action', disabled: isReadonlyView, click: c200UpdateAll }, "
    "c200Text('Update all', '全部更新')) : ''\n"
)
helpers = Path(__file__).with_name("update-all.js").read_text()
output = "".join(lines)
marker = "parsePackageData(data[1], packages.available);"
if output.count(marker) != 1:
    raise SystemExit("Missing Software disk space information")
output = output.replace(marker, "c200Free = mount.free;\n\t\t" + marker)

# Prevent the per-row Upgrade button from undoing the custom menu or theme.
anchor = "name = '%h'.format(name);"
if output.count(anchor) != 1:
    raise SystemExit("Unexpected Software row layout")
guard = '''if (btn.getAttribute('data-action') === 'upgrade' &&
            (name === 'luci-app-package-manager' || name === 'luci-theme-argon'))
            btn = E('button', { type: 'button', disabled: true, class: 'btn cbi-button-neutral' }, c200Text('Firmware OTA', '固件 OTA'));

        '''
output = output.replace(anchor, guard + anchor)
view.write_text(output.replace("return view.extend({", helpers + "\nreturn view.extend({"))

menu, backup = map(Path, sys.argv[2:])
routes = json.loads(menu.read_text())
entry = routes['admin/system/package-manager']
if entry['action'] != {'type': 'view', 'path': 'package-manager'} or not entry.get('depends', {}).get('acl'):
    raise SystemExit("Unexpected Software route or missing ACL")
entry['action']['path'] = view.stem
menu.write_text(json.dumps(routes) + "\n")
# No title means no duplicate navigation item. Preserve the original access checks.
backup.write_text(json.dumps({'admin/system/c200-software': {
    'action': entry['action'], 'depends': entry['depends']
}}) + "\n")
