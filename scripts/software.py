"""Build a firmware-owned Software view and a hidden backup route."""
from pathlib import Path
import json
import re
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
scripts = Path(__file__).resolve().parent
policy = (scripts.parent / 'ota/apps').read_text()
matches = re.findall(r'^allowed="([a-z0-9+._ -]+)"$', policy, re.M)
names = matches[0].split() if len(matches) == 1 else []
if not names or len(names) != len(set(names)) or any(not name[0].isalnum() for name in names):
    raise SystemExit("Invalid or duplicate Update all package names")
helpers = (scripts / "update-all.js").read_text()
helpers = helpers.replace("C200_ALLOWED_APPS", json.dumps(names))
output = "".join(lines)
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
