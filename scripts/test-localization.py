#!/usr/bin/env python3
"""从正式代码提取界面键，并核对两种语言的实际编译结果。"""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "App/Localizable.xcstrings"
CJK = re.compile(r"[\u3400-\u9fff]")
FORMAT = re.compile(r"%(?:(\d+)\$)?(lld|llu|ld|lu|d|u|@|f|lf|arg|%)")


def signature(value):
    arguments = []
    for position, kind in FORMAT.findall(value):
        if kind != "%":
            arguments.append((int(position) if position else len(arguments) + 1, kind))
    return sorted(arguments)


def debug_lines(source):
    result = set()
    conditional = []
    for number, line in enumerate(source.read_text().splitlines(), start=1):
        directive = line.strip()
        if directive.startswith("#if "):
            conditional.append(directive == "#if DEBUG")
        elif directive == "#else" and conditional and conditional[-1]:
            conditional[-1] = False
        elif directive == "#endif" and conditional:
            conditional.pop()
        if any(conditional):
            result.add(number)
    return result


def main():
    entries = json.loads(CATALOG.read_text())["strings"]
    problems = []
    for key, entry in entries.items():
        for locale in ["zh-Hans", "en"]:
            data = entry.get("localizations", {}).get(locale, {})
            forms = data.get("variations", {}).get("plural")
            if forms and locale == "en" and not {"one", "other"} <= set(forms):
                problems.append(f"{key} 缺少英文单数或复数")
            substitutions = data.get("substitutions", {})
            for name, part in substitutions.items():
                plural = part["variations"]["plural"]
                if not {"one", "other"} <= set(plural) or any(
                    branch.get("stringUnit", {}).get("state") != "translated"
                    or "%arg" not in branch["stringUnit"]["value"] for branch in plural.values()
                ):
                    problems.append(f"{key} 的替换字段 {name} 缺少复数译文")
            for form in (forms or {"plain": data}).values():
                unit = form.get("stringUnit", {})
                translated = unit.get("value", "")
                expanded = translated
                for name, part in substitutions.items():
                    expanded = expanded.replace(f"%#@{name}@", f"%{part['argNum']}${part['formatSpecifier']}")
                if not translated or unit.get("state") != "translated":
                    problems.append(f"{key} 缺少 {locale} 译文")
                elif locale == "en" and CJK.search(translated):
                    problems.append(f"{key} 的英文译文含有中文")
                elif signature(key) != signature(expanded):
                    problems.append(f"{key} 的 {locale} 格式参数不匹配：{translated}")

    sources = sorted(path for directory in ["App", "Features", "Packages/TartCore/Sources"]
                     for path in (ROOT / directory).rglob("*.swift"))
    # make build 已生成的类型化键可以逐字核对，包括 %d、%lld 和 %@。
    derived = Path(os.environ.get("DERIVED_DATA", ROOT / "build/DerivedData"))
    generated = derived / "Build/Intermediates.noindex/Tartkit.build/Debug/Tartkit.build/Objects-normal/arm64"
    typed = set()
    for resource in generated.glob("*.stringsdata"):
        data = json.loads(resource.read_text())
        source = Path(data.get("source", ""))
        if not source.is_file():
            continue
        # Xcode 重编源码后，内容相同的 stringsdata 保留原时间。
        obj = resource.with_suffix(".o")
        compiled_at = max(resource.stat().st_mtime, obj.stat().st_mtime if obj.is_file() else 0)
        if compiled_at < source.stat().st_mtime:
            continue
        skipped = debug_lines(source)
        for row in data.get("tables", {}).get("Localizable", []):
            line = row["location"]["startingLine"]
            if row["key"] and line not in skipped:
                typed.add((source, line, row["key"]))
                if row["key"] not in entries:
                    problems.append(f"{source.name}:{line} 缺少编译器生成的键 {row['key']}")
    locations = set()
    with tempfile.TemporaryDirectory(prefix="tartkit-localization-") as scratch:
        result = subprocess.run(["xcrun", "xcstringstool", "extract", "--all-potential-swift-keys",
                                 "--modern-localizable-strings", "--legacy-localizable-strings", "--SwiftUI",
                                 "--output-directory", scratch, *map(str, sources)], capture_output=True, text=True)
        if result.returncode:
            sys.exit(result.stderr or result.stdout)
        # Apple 轻量提取器在没有类型信息时会以 %arg 表示插值。
        shapes = {FORMAT.sub("%arg", key) for key in entries}
        for resource in sorted(Path(scratch).glob("*.stringsdata")):
            data = json.loads(resource.read_text())
            source = Path(data["source"])
            skipped = debug_lines(source)
            for table, rows in data["tables"].items():
                for row in rows:
                    key, line = row["key"], row["location"]["startingLine"]
                    if not key or line in skipped or (table == "__PotentialKeys" and not CJK.search(key)):
                        continue
                    locations.add((source, line, key))
                    if FORMAT.sub("%arg", key) not in shapes:
                        problems.append(f"{source.relative_to(ROOT)}:{line} 在词库中找不到 {key}")
        if problems:
            sys.exit("\n".join(problems))
        subprocess.run(["xcrun", "xcstringstool", "compile", str(CATALOG), "-o", scratch], check=True)
        subprocess.run(["xcrun", "swift", str(ROOT / "scripts/check-english-layout.swift"), scratch], check=True)
    print(f"已验证 {len(entries)} 个中英文键和 {len(locations)} 处正式代码文案，另有 {len(typed)} 处编译器查找键逐字匹配。")


if __name__ == "__main__":
    main()
