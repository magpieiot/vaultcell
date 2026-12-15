#!/usr/bin/env python3
"""dedupe-pbxproj-groups.py

xcodegen 2.43 在 `sources` 与 `resources` 同时覆盖同一目录时，会把同一个
PBXGroup 挂到两个父节点下。Xcode 拒绝打开这样的工程：

    Could not open "VaultCell"
    The "PBXGroup" with ID "..." has an invalid value for "children".
    The reference "Resources" is a member of more than one group, which is not allowed.

本脚本在 `xcodegen generate` 之后运行，把重复引用收敛到「根 group」这一处
——即 Xcode 自己保存工程时会做的规范化。

为什么保留根 group 那一份：Resources 组的 `path = VaultCell/Resources`
是相对根 group 解析的；挂到 `VaultCell` group 下会解析成
`VaultCell/VaultCell/Resources`，路径直接失效。

用法：
    python3 Scripts/dedupe-pbxproj-groups.py [pbxproj 路径]
退出码：0 = 无重复或已修复；1 = 仍有重复或文件无法解析。
"""
import re
import sys
from pathlib import Path

# 默认目标：优先取当前工作目录下的工程（xcodegen 是在项目根目录执行的），
# 其次退回脚本所在仓库的工程。这样在临时副本里也能正确工作。
_CWD_TARGET = Path("VaultCell.xcodeproj/project.pbxproj")
_REPO_TARGET = Path(__file__).resolve().parent.parent / "VaultCell.xcodeproj" / "project.pbxproj"
DEFAULT = _CWD_TARGET if _CWD_TARGET.is_file() else _REPO_TARGET

# 需要检查的 group 型对象
GROUP_KINDS = ("PBXGroup", "XCVersionGroup", "PBXVariantGroup")
# group 定义块：形如 "\t\tUID /* name */ = {\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = ( ... );"
BLOCK_RE = re.compile(
    r"\t\t([0-9A-F]{24})(?: /\* (.*?) \*/)? = \{\n"
    r"\t\t\tisa = (\w+);\n"
    r"\t\t\tchildren = \((.*?)\n\t\t\t\);",
    re.S,
)
CHILD_RE = re.compile(r"([0-9A-F]{24})(?: /\* (.*?) \*/)?")


def parse_groups(src: str):
    """返回 [(uid, name, kind, children_body, span)]，span 为整块在 src 中的位置。"""
    out = []
    for kind in GROUP_KINDS:
        m = re.search(
            rf"/\* Begin {kind} section \*/(.*?)/\* End {kind} section \*/", src, re.S
        )
        if not m:
            continue
        body, base = m.group(1), m.start(1)
        for b in BLOCK_RE.finditer(body):
            if b.group(3) != kind:
                continue
            out.append(
                (b.group(1), b.group(2) or "(root)", kind, b.group(4), (base + b.start(), base + b.end()))
            )
    return out


def find_duplicates(groups):
    """返回 {child_uid: [(parent_uid, parent_name, child_name)]}，只含被引用 >1 次的。"""
    owners = {}
    for uid, name, _kind, children, _span in groups:
        for c in CHILD_RE.finditer(children):
            owners.setdefault(c.group(1), []).append((uid, name, c.group(2) or "?"))
    return {k: v for k, v in owners.items() if len(v) > 1}


def main() -> int:
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    if not path.is_file():
        print(f"[dedupe-pbxproj] 找不到工程文件：{path}")
        return 1

    src = path.read_text(encoding="utf-8")
    groups = parse_groups(src)
    dups = find_duplicates(groups)

    if not dups:
        print(f"[dedupe-pbxproj] 校验通过：{len(groups)} 个 group，无重复引用。")
        return 0

    print(f"[dedupe-pbxproj] 发现 {len(dups)} 个被重复引用的 group，正在修复 ...")
    for child_uid, owners in dups.items():
        print(f"  - {child_uid}（{owners[0][2]}）被 {len(owners)} 个父节点引用：")
        for _puid, pname, _cname in owners:
            print(f"      父节点 {pname}")

    # 根 group：没有 path 的那个（sourceTree = "<group>" 且无 path）。
    # 简化处理：保留「父节点自身是根 group」的那一份，删除其余。
    root_uids = {
        uid
        for uid, _name, _kind, _children, span in groups
        if not re.search(r"\n\t\t\tpath = ", src[span[0] : span[1]])
    }

    edits = []  # (start, end, replacement)
    for child_uid, owners in dups.items():
        keep = next((o for o in owners if o[0] in root_uids), owners[0])
        drop = {o[0] for o in owners if o[0] != keep[0]}
        if not drop:
            continue
        for uid, name, kind, children, span in groups:
            if uid not in drop:
                continue
            body = src[span[0] : span[1]]
            new_body = re.sub(
                rf"\n\t\t\t\t{child_uid}(?: /\* .*? \*/)?,",
                "",
                body,
            )
            if new_body != body:
                edits.append((span[0], span[1], new_body))
                print(f"  - 已从父节点 {name} 中移除对 {child_uid} 的引用（保留在 {keep[1]}）")

    if not edits:
        print("[dedupe-pbxproj] 未能定位可移除的引用行，未改动文件。")
        return 1

    for start, end, replacement in sorted(edits, key=lambda e: -e[0]):
        src = src[:start] + replacement + src[end:]

    # 修复后复查
    remaining = find_duplicates(parse_groups(src))
    if remaining:
        print(f"[dedupe-pbxproj] 修复后仍有 {len(remaining)} 个重复引用：{list(remaining)}")
        return 1

    path.write_text(src, encoding="utf-8")
    print(f"[dedupe-pbxproj] 已写入 {path.name}，重复引用已全部消除。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
