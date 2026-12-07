#!/usr/bin/env bash
#
# repack-dsh-win.sh —— 重新打包 dsh 离线包（Windows x64）
#
# 用法（在 Git Bash 中执行）：
#   ./repack-dsh-win.sh                 # 打最新 stable 通道（npm 的 latest tag）
#   ./repack-dsh-win.sh alpha           # 打最新 alpha 通道
#   ./repack-dsh-win.sh 0.1.6-alpha.2   # 打指定版本
#   ./repack-dsh-win.sh --slim alpha    # 顺便摘掉 libreoffice 原生包（约 180MB+）
#   ./repack-dsh-win.sh --official      # 改用官方 registry（默认淘宝源）
#   ./repack-dsh-win.sh --reuse         # 复用上次留下的暂存目录，跳过安装
#   ./repack-dsh-win.sh --check         # 只查询 npm 上的版本情况，不打包
#
# 在一台联网的 win-x64 机器上执行。产物包含全部依赖，可直接搬到离线机。
#
# 与 Linux 版的差异：
#   1. 产物是 .zip（Windows 资源管理器双击即可解压），不是 .tar.gz；
#   2. 安装脚本是 install.cmd，不是 install.sh；
#   3. Windows 上 npm 用 .cmd/.ps1 shim 而非符号链接，因此没有 Linux 版
#      "node_modules 里混入绝对路径软链" 的那类问题（校验仍保留）；
#   4. 暂存目录默认放本地盘：npm 在网络盘上安装慢得多。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_CMD="$SCRIPT_DIR/install.cmd"

# Git Bash 自带的 GNU tar 不会写 zip，必须用 Windows 自带的 bsdtar
BSDTAR="/c/Windows/System32/tar.exe"

# ---------------- 参数解析 ----------------
SPEC=""
SLIM=0
CHECK=0
REUSE=0
REGISTRY="${DSH_NPM_REGISTRY:-https://registry.npmmirror.com}"
for arg in "$@"; do
  case "$arg" in
    --check)    CHECK=1 ;;
    --slim)     SLIM=1 ;;
    --reuse)    REUSE=1 ;;
    --official) REGISTRY="https://registry.npmjs.org/" ;;
    --taobao)   REGISTRY="https://registry.npmmirror.com" ;;
    --registry=*) REGISTRY="${arg#--registry=}" ;;
    -h|--help)
      awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"
      exit 0 ;;
    -*) echo "未知参数：$arg（可用：--slim / --reuse / --check / --official / --taobao / --registry=URL）" >&2; exit 1 ;;
    *)  SPEC="$arg" ;;
  esac
done
[ -n "$SPEC" ] || SPEC="latest"

OUT_DIR="${OUT_DIR:-$SCRIPT_DIR}"

# ---------------- 只查询版本 ----------------
if [ "$CHECK" -eq 1 ]; then
  echo "本地已打好的包："
  for f in "$OUT_DIR"/dsh-offline-*-win-x64.zip; do
    [ -e "$f" ] || continue
    printf '  %s  %s\n' "$(basename "$f")" "$(du -h "$f" | cut -f1)"
  done
  echo
  echo "registry：$REGISTRY"
  echo
  echo "npm dist-tags："
  npm view @deepseek-ai/dsh dist-tags --json --registry="$REGISTRY" 2>/dev/null | sed 's/^/  /'
  echo
  echo "npm 最近 6 个版本："
  npm view @deepseek-ai/dsh time --json --registry="$REGISTRY" 2>/dev/null | node -e '
    let s = ""; process.stdin.on("data", d => s += d).on("end", () => {
      const t = JSON.parse(s); delete t.created; delete t.modified;
      Object.entries(t).sort((a, b) => new Date(b[1]) - new Date(a[1])).slice(0, 6)
        .forEach(([v, d]) => console.log("  " + v.padEnd(20) + d));
    });'
  echo
  echo "提示：npx @deepseek-ai/dsh 解析的是 latest tag；最新特性通常在 alpha。"
  exit 0
fi

# 暂存目录必须落在本地磁盘上：网络盘（UNC/SMB）上 npm 安装会慢很多。
# 注意 Git Bash 的 $HOME 未必是本地盘（曾遇到 HOME 指向映射的网络驱动器），
# 所以优先用 Windows 的 USERPROFILE。
if [ -n "${STAGE_DIR:-}" ]; then
  STAGE="$STAGE_DIR"
elif [ -n "${USERPROFILE:-}" ] && command -v cygpath >/dev/null 2>&1; then
  STAGE="$(cygpath -u "$USERPROFILE")/dsh-win-stage"
else
  STAGE="$HOME/dsh-win-stage"
fi

# 盘符类型：3=本地固定盘，4=网络驱动器。wmic 在新版 Windows 上可能已移除，
# 取不到就静默跳过（只是少个提醒，不影响打包）。
warn_if_network() {
  local p="$1" label="$2" win drive t
  win="$(cygpath -w "$p" 2>/dev/null || echo "$p")"
  case "$win" in
    \\\\*)
      echo "  ! $label 在 UNC 网络路径（$win）上，会明显变慢" >&2
      return 0 ;;
  esac
  drive="$(printf '%s' "$win" | cut -c1)"
  t="$(wmic logicaldisk where "DeviceID='$drive:'" get DriveType 2>/dev/null \
        | tr -d ' \r' | grep -E '^[0-9]+$' | head -1 || true)"
  if [ "$t" = "4" ]; then
    echo "  ! $label 在网络驱动器 $drive: 上，会明显变慢；" >&2
    echo "    可用 STAGE_DIR / OUT_DIR 环境变量指向本地盘" >&2
  fi
  return 0
}

# ---------------- 环境检查 ----------------
command -v node >/dev/null 2>&1 || { echo "错误：未找到 node" >&2; exit 1; }
[ -f "$INSTALL_CMD" ] || { echo "错误：找不到 $INSTALL_CMD，请确认它和本脚本在同目录" >&2; exit 1; }
[ -x "$BSDTAR" ] || { echo "错误：找不到 $BSDTAR，本脚本依赖 Windows 自带的 tar.exe 生成 zip" >&2; exit 1; }

PLATFORM="$(node -p 'process.platform + "-" + process.arch')"
if [ "$PLATFORM" != "win32-x64" ]; then
  echo "错误：本脚本只在 win32-x64 上工作，当前是 $PLATFORM" >&2
  echo "      离线包里的原生模块是按打包机的平台选的，必须同平台打包。" >&2
  exit 1
fi
echo "打包机：win32-x64 / Node.js $(node -p 'process.versions.node')"
echo "registry：$REGISTRY"
echo "暂存目录：$STAGE"
warn_if_network "$STAGE" "暂存目录"
warn_if_network "$OUT_DIR" "产物目录"
echo "目标版本：@deepseek-ai/dsh@$SPEC"

# ---------------- 拉取依赖 ----------------
if [ "$REUSE" -eq 1 ] && [ -f "$STAGE/node_modules/@deepseek-ai/dsh/package.json" ]; then
  echo
  echo "--reuse：复用已有暂存目录，跳过安装"
  cd "$STAGE"
else
  rm -rf "$STAGE"
  mkdir -p "$STAGE"
  cd "$STAGE"

  # 不使用 npm init：它拿目录名当包名，目录名含点号或大写时会直接报错
  cat > package.json <<'JSON'
{
  "name": "dsh-offline-stage",
  "version": "0.0.0",
  "private": true
}
JSON

  echo
  echo "正在安装依赖（约 490 个包，通常 3-5 分钟）..."
  npm install "@deepseek-ai/dsh@$SPEC" \
    --no-audit --no-fund --registry="$REGISTRY" 2>&1 | tail -5
fi

# ---------------- 可选瘦身 ----------------
# 注意：绝不能用 `npm install --omit=optional` 代替，那会连带干掉
# node-pty / sharp / koffi 等平台原生模块，包直接不能用。
if [ "$SLIM" -eq 1 ]; then
  WASM_PKG="node_modules/@deepseek-ai/libreoffice-kit-wasm"
  NATIVE_PKG="node_modules/@deepseek-ai/libreoffice-kit-win32-x64"
  for pkg in "$WASM_PKG" "$NATIVE_PKG"; do
    if [ -d "$pkg" ]; then
      echo "  --slim：摘除 $(basename "$pkg")（$(du -sh "$pkg" | cut -f1)）"
      rm -rf "$pkg"
    fi
  done
fi

# ---------------- 校验 ----------------
VERSION="$(node -p "require('./node_modules/@deepseek-ai/dsh/package.json').version")"
SUFFIX=""
[ "$SLIM" -eq 1 ] && SUFFIX="-slim"
OUT="$OUT_DIR/dsh-offline-${VERSION}${SUFFIX}-win-x64.zip"
echo
echo "实际装入版本：$VERSION"
echo "产物将写入：$(basename "$OUT")"

fail=0

# 1. 原生模块是否齐全
natives="$(find node_modules -name '*.node' 2>/dev/null | wc -l)"
if [ "$natives" -eq 0 ]; then
  echo "  ✗ 未发现任何原生模块，依赖树不完整" >&2; fail=1
else
  echo "  ✓ 原生模块 $natives 个"
fi

# 2. 关键 win32-x64 原生模块必须到位（防止误打成其它平台的包）
check_native() {
  # $1 = 描述，$2 = 包目录（用 find 递归找，.node 常放在 lib/ 或 prebuilt/ 子目录下）
  local desc="$1" dir="$2" hit
  hit="$(find "$dir" -name '*.node' 2>/dev/null | head -1 || true)"
  if [ -z "$hit" ]; then
    echo "  ✗ 缺少 win32-x64 原生模块：$desc（$dir 下无 .node）" >&2
    fail=1
  fi
}
check_native "node-pty conpty"            "node_modules/node-pty/prebuilds/win32-x64"
check_native "sharp"                      "node_modules/@img/sharp-win32-x64"
check_native "koffi"                      "node_modules/@koromix/koffi-win32-x64"
check_native "node-addon-require-builtin" "node_modules/node-addon-require-builtin-win32-x64-msvc"
[ "$fail" -eq 0 ] && echo "  ✓ win32-x64 关键原生模块齐全"

# 3. 绝对不能有指向打包机绝对路径的软链（搬到离线机会全断）
abs_links="$(find node_modules -type l -lname '/*' 2>/dev/null | wc -l)"
if [ "$abs_links" -ne 0 ]; then
  echo "  ✗ 发现 $abs_links 条绝对路径软链，离线机解压后会断链" >&2
  find node_modules -type l -lname '/*' | head -5 >&2
  fail=1
else
  echo "  ✓ 无绝对路径软链"
fi

# 4. 断链检查
broken="$(find node_modules -xtype l 2>/dev/null | wc -l)"
if [ "$broken" -ne 0 ]; then
  echo "  ✗ 发现 $broken 条断链" >&2; fail=1
else
  echo "  ✓ 无断链"
fi

# 5. 入口能不能跑
if ./node_modules/.bin/dsh --version >/dev/null 2>&1; then
  echo "  ✓ dsh 入口可执行"
else
  echo "  ✗ dsh 入口无法运行" >&2; fail=1
fi

[ "$fail" -eq 0 ] || { echo; echo "校验未通过，已中止打包。暂存目录：$STAGE" >&2; exit 1; }

# ---------------- 打包 ----------------
# 带上 install.cmd，离线机解压后直接跑
cp "$INSTALL_CMD" "$STAGE/install.cmd"

rm -f "$OUT"
echo
echo "正在压缩（约 600MB，请耐心等待）..."
# 用 bsdtar：-a 按扩展名选格式，.zip → zip
"$BSDTAR" -a -c -f "$OUT" -C "$STAGE" package.json package-lock.json install.cmd node_modules

SIZE="$(du -h "$OUT" | cut -f1)"
SUM="$(sha256sum "$OUT" | cut -d' ' -f1)"

rm -rf "$STAGE"

cat <<EOF

────────────────────────────────────────
产物   $OUT
大小   $SIZE
版本   $VERSION
SHA256 $SUM
────────────────────────────────────────

离线机上执行：

  1) 解压到任意目录（右键「全部解压缩」，或用 tar -xf）
  2) 进入该目录，双击 install.cmd（或在 cmd 中执行）
  3) dsh.cmd web --no-open

EOF
