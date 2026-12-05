#!/usr/bin/env python3
"""게임 안 글자가 모두 글꼴(subset)에 있는지 확인한다. 없는 글자는 웹에서 네모로 나온다."""
import pathlib, sys
root = pathlib.Path(__file__).resolve().parent.parent
have = set((root / "assets/fonts/chars.txt").read_text(encoding="utf-8")) | {"\n", "\t"}
missing = {}
for p in list(root.glob("scripts/*.gd")) + list(root.glob("data/*.json")):
    for n, line in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
        s = line.split("#", 1)[0] if p.suffix == ".gd" else line
        if p.suffix == ".gd" and "##" in line:
            s = line.split("##", 1)[0]
        for ch in s:
            if ord(ch) > 0x7E and ch not in have:
                missing.setdefault(ch, []).append(f"{p.relative_to(root)}:{n}")
if missing:
    for ch, where in sorted(missing.items()):
        print(f"글꼴에 없는 글자 {ch!r} (U+{ord(ch):04X}): {', '.join(where[:3])}")
    sys.exit(1)
print("글꼴 확인: 빠진 글자 없음")
