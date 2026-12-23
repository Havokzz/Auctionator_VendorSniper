"""Runs Profiteer's checks: tools/check.py (Lua 5.1 syntax, line lengths), then every tools/tests/test_*.py.

    python tools/run_tests.py            everything
    python tools/run_tests.py sales      only the tests whose file name contains "sales"

Needs Python 3 and lupa (pip install lupa). Exits 1 if anything fails, so GitHub's workflows stop on it: every
push and pull request runs it (.github/workflows/tests.yml), and a release runs it before uploading.
Set ADDON_DIR to run the tests against another copy of the add-on folder (an older version, to see a bug).
"""
import glob
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def run(label, args, cwd):
    started = time.time()
    result = subprocess.run([sys.executable] + args, cwd=cwd, capture_output=True, text=True, encoding="utf-8",
                            errors="replace", env={**os.environ, "PYTHONIOENCODING": "utf-8"})
    seconds = time.time() - started
    output = (result.stdout + result.stderr).strip()
    lines = output.splitlines()
    summary = [line for line in lines if "checks passed" in line or line.startswith("PASS")]
    last = summary[-1] if summary else (lines[-1] if lines else "")
    if result.returncode == 0:
        print(f"  ok    {label}  ({last}, {seconds:.1f}s)")
        return True
    print(f"  FAIL  {label}  ({seconds:.1f}s)")
    print("\n".join("        " + line for line in output.splitlines()[-40:]))
    return False


def main():
    # a Windows console may not have every character a failing test prints (item names in other languages)
    sys.stdout.reconfigure(errors="replace")
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    results = []
    if not only:
        results.append(run("check.py", [os.path.join(HERE, "check.py")], os.path.dirname(HERE)))
    tests_dir = os.path.join(HERE, "tests")
    for path in sorted(glob.glob(os.path.join(tests_dir, "test_*.py"))):
        name = os.path.basename(path)
        if only and only not in name:
            continue
        results.append(run(name, [path], tests_dir))
    failed = results.count(False)
    print(f"\n{len(results) - failed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
