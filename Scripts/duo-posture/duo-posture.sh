#!/bin/bash
# iPhone Duo 姿态回归工具
#
# Xcode 27.2 没有公开的折叠命令：simctl / devicectl / XCTest 都没有（XCUIHinge 要 Xcode 27.3）。
# 这里通过模拟器内 HID 注入复刻 Device Hub 铰链滑块的事件，实现脚本化切姿态 + 截图。
# 私有接口，升级 Xcode 后可能失效，见同目录 hinge_helper.m 顶部说明。
#
# 用法：
#   duo-posture.sh build                      只编译 helper
#   duo-posture.sh status                     角度 / 朝向 / 哪块屏在用
#   duo-posture.sh open | close | book | laptop | tent
#   duo-posture.sh angle <0-180>              任意角度
#   duo-posture.sh orient <portrait|landscape-left|landscape-right|pud>
#   duo-posture.sh shots [输出目录]            姿态矩阵截图（默认 build/duo-posture/shots）
#
# 设备选择：默认取唯一已启动的 iPhone Duo；多台时用 -d <UDID> 或环境变量 DUO_DEVICE 指定。
# 姿态预设：close=0°  open=180°  book=130°  laptop=130°+landscape-left  tent=90°+landscape-right

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="$ROOT/Scripts/duo-posture/hinge_helper.m"
CACHE="$ROOT/build/duo-posture"

DEVICE="${DUO_DEVICE:-}"
while [[ $# -gt 0 && "$1" == "-d" ]]; do DEVICE="$2"; shift 2; done

die() { echo "error: $*" >&2; exit 1; }

# ---------------------------------------------------------------- 设备与 helper

pick_device() {
  if [[ -n "$DEVICE" ]]; then echo "$DEVICE"; return; fi
  local udids
  udids=$(xcrun simctl list devices --json | python3 -c '
import json, sys
data = json.load(sys.stdin)["devices"]
for runtime in data.values():
    for dev in runtime:
        if dev.get("state") == "Booted" and "Duo" in dev.get("name", ""):
            print(dev["udid"])
')
  local count
  count=$(printf '%s' "$udids" | grep -c . || true)
  case "$count" in
    0) die "没有已启动的 iPhone Duo 模拟器，先 xcrun simctl boot <UDID>" ;;
    1) printf '%s\n' "$udids" ;;
    *) die "有多台 iPhone Duo 已启动，用 -d <UDID> 或 DUO_DEVICE 指定：
$udids" ;;
  esac
}

build_helper() {
  local key bin
  key=$(shasum -a 256 "$SRC" | cut -c1-12)
  bin="$CACHE/hinge_helper-$key"
  if [[ ! -x "$bin" ]]; then
    mkdir -p "$CACHE"
    xcrun -sdk iphonesimulator clang -arch arm64 -mios-simulator-version-min=17.0 -O2 -fobjc-arc \
      -o "$bin.tmp" "$SRC" \
      -framework IOKit -framework CoreFoundation -framework Foundation -framework CoreMotion \
      || die "编译 hinge_helper 失败"
    codesign -f -s - "$bin.tmp" >/dev/null 2>&1 || die "签名 hinge_helper 失败"
    mv "$bin.tmp" "$bin"
  fi
  echo "$bin"
}

# ---------------------------------------------------------------- 姿态与状态

run_helper() { xcrun simctl spawn "$DEVICE" "$HELPER" "$@"; }

angle() { run_helper set "$1" "${2:-6}"; }
orient() { run_helper orient "$1"; sleep 2; }
read_angle() { run_helper get 2>/dev/null || echo "?"; }

# 当前承载 UI 的屏：LCD = 外屏，LCD-1 = 内屏
active_display() {
  xcrun devicectl device info displays --device "$DEVICE" -q -j - 2>/dev/null | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    print("primary-1"); raise SystemExit
def walk(node):
    if isinstance(node, dict):
        if node.get("active") is True and "name" in node:
            yield node["name"]
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)
names = list(walk(data))
print("primary" if "LCD" in names else "primary-1")
'
}

status() {
  echo "device:  $DEVICE"
  echo "angle:   $(read_angle)°"
  xcrun devicectl device info displays --device "$DEVICE" -q -j - 2>/dev/null | python3 -c '
import json, sys
data = json.load(sys.stdin)
for disp in data["result"]["displays"]:
    name = disp["name"]
    role = "外屏" if name == "LCD" else "内屏"
    flag = "  <-- 承载 UI" if disp.get("active") else ""
    print("display: %s (%s) %s%s" % (name, role, disp["currentOrientation"], flag))
'
}

# ---------------------------------------------------------------- 截图矩阵

shot() {  # shot <输出文件> ；自动抓当前承载 UI 的那块屏
  sleep 6
  local display; display=$(active_display)
  xcrun simctl io "$DEVICE" screenshot --display="$display" "$1" >/dev/null 2>&1 \
    || die "截图失败：$1"
  echo "  $(basename "$1")  angle=$(read_angle)°  display=$display"
}

shots() {
  local out="${1:-$CACHE/shots}"
  mkdir -p "$out"
  echo "输出目录：$out"

  echo "[1/5] closed 0° portrait"
  orient portrait; angle 0;  shot "$out/1-closed-outer.png"

  echo "[2/5] open 180° portrait（内屏横放）"
  angle 180;              shot "$out/2-open-180-inner.png"

  echo "[3/5] book 130° portrait"
  angle 130;              shot "$out/3-book-130-inner.png"

  echo "[4/5] laptop 130° landscape-left（内屏竖放）"
  orient landscape-left; angle 130; shot "$out/4-laptop-130-inner.png"

  echo "[5/5] open 180° landscape-left"
  angle 180;              shot "$out/5-open-180-landscape-inner.png"

  orient portrait; angle 180
  echo "完成，设备已回到展开竖持"
}

# ---------------------------------------------------------------- 入口

[[ $# -ge 1 ]] || { sed -n '3,20p' "${BASH_SOURCE[0]}"; exit 64; }
DEVICE="$(pick_device)"
HELPER="$(build_helper)"

case "$1" in
  build)   echo "$HELPER" ;;
  status)  status ;;
  open)    angle 180 ;;
  close)   angle 0 ;;
  book)    angle 130 ;;
  laptop)  orient landscape-left; angle 130 ;;
  tent)    orient landscape-right; angle 90 ;;
  angle)   [[ $# -ge 2 ]] || die "angle 需要角度值"; angle "$2" ;;
  orient)  [[ $# -ge 2 ]] || die "orient 需要朝向值"; orient "$2" ;;
  shots)   shots "${2:-}" ;;
  *)       die "未知子命令：$1" ;;
esac
