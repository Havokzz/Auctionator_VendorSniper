"""Loads the whole add-on and checks how long ago something was, as every tab writes it: minutes, then only hours, then
only days; and that no text adds a second "ago" to it."""
import re

from harness import ADDON, GAME, Checker, load, new_lua, toc_files

lua = new_lua()
lua.execute(GAME)
for path in toc_files():
    load(lua, path)
c = Checker()
for seconds, text in ((0, "just now"), (59, "just now"), (60, "1 min ago"), (3599, "59 min ago"), (3600, "1h ago"),
                      (16 * 3600 + 52 * 60, "16h ago"), (86399, "23h ago"), (86400, "1d ago"), (200000, "2d ago")):
    seen = lua.eval(f"VS.UI.TimeAgo({seconds})")
    c.check(seen == text, f"{seconds} seconds: {text} ({seen})")
for path in toc_files():
    source = open(path if ":" in path or path.startswith("/") else ADDON + path, encoding="utf-8").read()
    for line in source.splitlines():
        if "TimeAgo(" in line and "function" not in line:
            c.check(not re.search(r'%s ago|\.\. " ago', line), f"one ago: {line.strip()[:90]}")
c.done()
