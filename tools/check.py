"""Checks the add-on's Lua files before a commit or release (not part of the add-on; .pkgmeta leaves tools out).

    python tools/check.py [folder]      (default: Auctionator_VendorSniper)

1. Lua 5.1 syntax, the version WoW uses: each file is compiled (loaded, not run) with real Lua 5.1 through the
   lupa package (pip install lupa).
2. Lines longer than 120 characters (the project's limit).
3. Strings left open at the end of a line: a quote that doesn't close on its own line. Lua only allows that with
   a backslash, so it's almost always a string broken across lines by mistake.
4. The .toc's file list: a Lua file that isn't in it never loads, and one listed but not there is an error in game.

Exits with 1 when anything is found, so it can stop a script.
"""
import glob
import os
import sys

MAX_LINE = 120


def syntax_errors(files):
    try:
        from lupa.lua51 import LuaRuntime
    except ImportError:
        print("syntax: skipped, lupa isn't installed (pip install lupa)")
        return None
    compile_only = LuaRuntime().eval("function(source, name) local _, err = loadstring(source, name) return err end")
    errors = []
    for path in files:
        with open(path, encoding="utf-8") as f:
            err = compile_only(f.read(), "@" + path)
        if err:
            errors.append(err)
    return errors


def open_strings(path, text):
    """Lines where a quoted string is still open at the end of the line (outside comments and [[long strings]])."""
    found = []
    long_close = None  # "]]", "]=]"... while inside a long string or long comment
    for number, line in enumerate(text.split("\n"), 1):
        i, quote = 0, None
        while i < len(line):
            if long_close:
                end = line.find(long_close, i)
                if end < 0:
                    break
                i, long_close = end + len(long_close), None
                continue
            c = line[i]
            if quote:
                if c == "\\":
                    i += 2
                    continue
                if c == quote:
                    quote = None
            elif c in "\"'":
                quote = c
            elif line.startswith("--", i):
                rest = line[i + 2:]
                level = LongOpen(rest)
                if level is None:
                    break  # a line comment: the rest of the line doesn't count
                long_close, i = "]" + "=" * level + "]", i + 2 + level + 2
                continue
            elif c == "[":
                level = LongOpen(line[i:])
                if level is not None:
                    long_close, i = "]" + "=" * level + "]", i + level + 2
                    continue
            i += 1
        if quote and not line.rstrip().endswith("\\"):
            found.append(f"{path}:{number}: string left open at the end of the line")
    return found


def LongOpen(text):
    """The level of a long bracket starting `text` ([[ is 0, [=[ is 1...), or None."""
    if not text.startswith("["):
        return None
    level = 0
    while level + 1 < len(text) and text[level + 1] == "=":
        level += 1
    return level if level + 1 < len(text) and text[level + 1] == "[" else None


def toc_problems(folder, files):
    """Lua files missing from the folder's .toc, and files it lists twice or that aren't there."""
    found = []
    for toc in glob.glob(os.path.join(folder, "*.toc")):
        with open(toc, encoding="utf-8-sig") as f:
            listed = [line.strip().replace("\\", "/") for line in f if line.strip() and not line.startswith("#")]
        there = {os.path.relpath(path, folder).replace(os.sep, "/") for path in files}
        found += [f"{toc}: {name} isn't listed, so it never loads" for name in sorted(there - set(listed))]
        found += [f"{toc}: {name} is listed twice" for name in sorted({n for n in listed if listed.count(n) > 1})]
        found += [f"{toc}: {name} is listed but isn't there" for name in listed
                  if not os.path.isfile(os.path.join(folder, name))]
    return found


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else "Auctionator_VendorSniper"
    files = sorted(glob.glob(os.path.join(folder, "**", "*.lua"), recursive=True))
    if not files:
        print(f"no Lua files in {folder}")
        return 1
    problems = 0

    errors = syntax_errors(files)
    if errors is not None:
        for err in errors:
            print("syntax:", err)
        problems += len(errors)

    for path in files:
        with open(path, encoding="utf-8") as f:
            text = f.read().replace("\r\n", "\n")
        for number, line in enumerate(text.split("\n"), 1):
            if len(line) > MAX_LINE:
                print(f"length: {path}:{number}: {len(line)} characters")
                problems += 1
        for finding in open_strings(path, text):
            print("string:", finding)
            problems += 1

    for finding in toc_problems(folder, files):
        print("toc:", finding)
        problems += 1

    print(f"checked {len(files)} files: {problems} problem{'' if problems == 1 else 's'}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
