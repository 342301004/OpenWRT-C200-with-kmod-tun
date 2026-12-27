"""Add a batch action to the checked-out LuCI Software view before minification."""
from pathlib import Path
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
view.write_text(output.replace("return view.extend({", helpers + "\nreturn view.extend({"))
