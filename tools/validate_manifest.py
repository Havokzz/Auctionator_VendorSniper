"""Validate the WoW addon TOC file list and Forever metadata."""
from pathlib import Path, PurePosixPath


ROOT = Path(__file__).resolve().parents[1]
ADDON = ROOT / "Auctionator_VendorSniper"
TOC = ADDON / "Auctionator_VendorSniper.toc"


def main():
    lines = TOC.read_text(encoding="utf-8").splitlines()
    metadata = {}
    files = []
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            if line.startswith("## ") and ":" in line:
                key, value = line[3:].split(":", 1)
                metadata[key.strip()] = value.strip()
            continue
        normalized = line.replace("\\", "/")
        path = PurePosixPath(normalized)
        if path.is_absolute() or ".." in path.parts:
            raise SystemExit(f"unsafe TOC path: {line}")
        if normalized in files:
            raise SystemExit(f"duplicate TOC entry: {line}")
        if not (ADDON / Path(*path.parts)).is_file():
            raise SystemExit(f"TOC file does not exist: {line}")
        files.append(normalized)

    required = {
        "Interface": "16001",
        "Dependencies": "Auctionator",
    }
    for key, expected in required.items():
        if metadata.get(key) != expected:
            raise SystemExit(f"expected ## {key}: {expected}; got {metadata.get(key)!r}")
    if "VendorSniperDB" not in metadata.get("SavedVariables", "").split(", "):
        raise SystemExit("VendorSniperDB must remain a SavedVariables entry")

    declared_lua = {name for name in files if name.lower().endswith(".lua")}
    actual_lua = {
        path.relative_to(ADDON).as_posix()
        for path in ADDON.rglob("*.lua")
        if path.is_file()
    }
    if declared_lua != actual_lua:
        missing = sorted(actual_lua - declared_lua)
        stale = sorted(declared_lua - actual_lua)
        raise SystemExit(f"TOC Lua file mismatch; missing={missing}, stale={stale}")

    print(f"TOC valid: {len(files)} entries, {len(declared_lua)} Lua files, Interface {metadata['Interface']}")


if __name__ == "__main__":
    main()
