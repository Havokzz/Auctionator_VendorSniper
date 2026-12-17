"""Shared pieces for Profiteer's offline tests (tools/tests/test_*.py, run by tools/run_tests.py).

The tests run the add-on's real Lua files under Lua 5.1 (lupa) against stand-ins for the game's API. They can't
catch everything the real client does differently, but they do catch load-order mistakes and nil errors.

    from harness import ADDON, new_lua, load, Checker
"""
import os
import sys

from lupa.lua51 import LuaRuntime

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
# the add-on folder; a test can be pointed at another copy (an older version, to show a bug) with ADDON_DIR
ADDON = os.environ.get("ADDON_DIR") or os.path.join(ROOT, "Auctionator_VendorSniper")
ADDON = ADDON.replace("\\", "/").rstrip("/") + "/"
ADDON_NAME = "Auctionator_VendorSniper"


def new_lua():
    return LuaRuntime(unpack_returned_tuples=True)


def load(lua, path, vs=None, name=ADDON_NAME):
    """Runs one of the add-on's files the way the game does: as a chunk given (addon name, private table)."""
    with open(ADDON + path.replace("\\", "/"), encoding="utf-8") as f:
        source = f.read()
    chunk = lua.eval("function(src, n) return assert(loadstring(src, n)) end")(source, path.replace("\\", "/"))
    return chunk(name, vs if vs is not None else lua.globals().VS)


def toc_files():
    """The add-on's Lua files in the order its TOC loads them."""
    files = []
    with open(ADDON + ADDON_NAME + ".toc", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and line.endswith(".lua"):
                files.append(line.replace("\\", "/"))
    return files


class Checker:
    """check(condition, what): prints ok/FAIL; done() prints the total and exits 1 if anything failed."""

    def __init__(self):
        self.passed, self.failed = 0, []

    def check(self, condition, what):
        if condition:
            self.passed += 1
            print("ok:", what)
        else:
            self.failed.append(what)
            print("FAIL:", what)

    def done(self):
        if self.failed:
            print(f"\n{len(self.failed)} of {self.passed + len(self.failed)} checks FAILED")
            sys.exit(1)
        print(f"\nall {self.passed} checks passed")


# The game's item API is strict: C_Item.GetItemInfo errors on nil, as in the real client (Disenchant-only scans
# in 2.8.2 hit this). Tests that stand in for C_Item should go through STRICT_ITEM_INFO.
STRICT_ITEM_INFO = r"""
function StrictItemInfo(lookup)
  return function(item)
    if item == nil or (type(item) ~= "number" and type(item) ~= "string") then
      error("Usage: local itemInfo = C_Item.GetItemInfo(itemInfo)", 2)
    end
    return lookup(item)
  end
end
"""
