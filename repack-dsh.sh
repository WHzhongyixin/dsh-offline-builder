#!/usr/bin/env bash
#
# repack-dsh.sh —— 重新打包 dsh 离线包（linux-x64 / glibc）
#
# 用法：
#   ./repack-dsh.sh                 # 打最新 stable 通道（npm 的 latest tag）
#   ./repack-dsh.sh alpha           # 打最新 alpha 通道
#   ./repack-dsh.sh 0.1.6-alpha.2   # 打指定版本
#   ./repack-dsh.sh --slim alpha    # 顺便摘掉 186MB 的 libreoffice wasm 包
#   ./repack-dsh.sh --check         # 只查询 npm 上的版本情况，不打包
#
# 在一台联网的 linux-x64 机器上执行。产物包含全部依赖，可直接搬到离线机。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_SH="$SCRIPT_DIR/install.sh"

# ---------------- 参数解析 ----------------
SPEC=""
SLIM=0
CHECK=0
for arg in "$@"; do
  case "$arg" in
    --check) CHECK=1 ;;
    --slim)  SLIM=1 ;;
    -h|--help)
      awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"
      exit 0 ;;
    -*) echo "未知参数：$arg（可用：--slim / --check）" >&2; exit 1 ;;
    *)  SPEC="$arg" ;;
  esac
done
[ -n "$SPEC" ] || SPEC="latest"

# ---------------- 只查询版本 ----------------
if [ "$CHECK" -eq 1 ]; then
  echo "本地已打好的包："
  for f in "$SCRIPT_DIR"/dsh-offline-*.tar.gz; do
    [ -e "$f" ] || continue
    printf '  %s  %s\n' "$(basename "$f")" "$(du -h "$f" | cut -f1)"
  done
  echo
  echo "npm dist-tags："
  npm dist-tag ls @deepseek-ai/dsh 2>/dev/null | sed 's/^/  /'
  echo
  echo "npm 最近 6 个版本："
  npm view @deepseek-ai/dsh time --json 2>/dev/null | node -e '
    let s = ""; process.stdin.on("data", d => s += d).on("end", () => {
      const t = JSON.parse(s); delete t.created; delete t.modified;
      Object.entries(t).sort((a, b) => new Date(b[1]) - new Date(a[1])).slice(0, 6)
        .forEach(([v, d]) => console.log("  " + v.padEnd(20) + d));
    });'
  echo
  echo "提示：npx @deepseek-ai/dsh 解析的是 latest tag；最新特性通常在 alpha。"
  exit 0
fi

STAGE="${STAGE_DIR:-$SCRIPT_DIR/repack-stage}"

# ---------------- 环境检查 ----------------
command -v node >/dev/null 2>&1 || { echo "错误：未找到 node" >&2; exit 1; }
[ -f "$INSTALL_SH" ] || { echo "错误：找不到 $INSTALL_SH，请确认它和本脚本在同目录" >&2; exit 1; }

PLATFORM="$(node -p 'process.platform + "-" + process.arch')"
if [ "$PLATFORM" != "linux-x64" ]; then
  echo "错误：本脚本只在 linux-x64 上工作，当前是 $PLATFORM" >&2
  echo "      离线包里的原生模块是按打包机的平台选的，必须同平台打包。" >&2
  exit 1
fi
echo "打包机：linux-x64 / Node.js $(node -p 'process.versions.node')"
echo "目标版本：@deepseek-ai/dsh@$SPEC"

# ---------------- 拉取依赖 ----------------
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
echo "正在安装依赖（约 520 个包，通常 30-60 秒）..."
npm install "@deepseek-ai/dsh@$SPEC" --no-audit --no-fund 2>&1 | tail -5

# ---------------- 可选瘦身 ----------------
# 注意：绝不能用 `npm install --omit=optional` 代替，那会连带干掉
# node-pty / sharp / koffi 等平台原生模块，包直接不能用。
if [ "$SLIM" -eq 1 ]; then
  WASM_PKG="node_modules/@deepseek-ai/libreoffice-kit-wasm"
  if [ -d "$WASM_PKG" ]; then
    echo "  --slim：摘除 $(basename "$WASM_PKG")（$(du -sh "$WASM_PKG" | cut -f1)）"
    rm -rf "$WASM_PKG"
  else
    echo "  --slim：本版本没有 $WASM_PKG，跳过"
  fi
fi

# ---------------- 校验 ----------------
VERSION="$(node -p "require('./node_modules/@deepseek-ai/dsh/package.json').version")"
SUFFIX=""
[ "$SLIM" -eq 1 ] && SUFFIX="-slim"
OUT="$SCRIPT_DIR/dsh-offline-${VERSION}${SUFFIX}-linux-x64.tar.gz"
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

# 2. 绝对不能有指向打包机绝对路径的软链（搬到离线机会全断）
abs_links="$(find node_modules -type l -lname '/*' 2>/dev/null | wc -l)"
if [ "$abs_links" -ne 0 ]; then
  echo "  ✗ 发现 $abs_links 条绝对路径软链，离线机解压后会断链" >&2
  find node_modules -type l -lname '/*' | head -5 >&2
  fail=1
else
  echo "  ✓ 无绝对路径软链"
fi

# 3. 断链检查
broken="$(find node_modules -xtype l 2>/dev/null | wc -l)"
if [ "$broken" -ne 0 ]; then
  echo "  ✗ 发现 $broken 条断链" >&2; fail=1
else
  echo "  ✓ 无断链"
fi

# 4. 入口能不能跑
if ./node_modules/.bin/dsh --version >/dev/null 2>&1; then
  echo "  ✓ dsh 入口可执行"
else
  echo "  ✗ dsh 入口无法运行" >&2; fail=1
fi

[ "$fail" -eq 0 ] || { echo; echo "校验未通过，已中止打包。暂存目录：$STAGE" >&2; exit 1; }

# ---------------- 打包 ----------------
# 带上 install.sh，离线机解压后直接跑
cp "$INSTALL_SH" "$STAGE/install.sh"
chmod 755 "$STAGE/install.sh"

echo
echo "正在压缩..."
tar czf "$OUT" -C "$STAGE" package.json package-lock.json install.sh node_modules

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

  sudo mkdir -p /opt/dsh
  sudo tar xzf $(basename "$OUT") -C /opt/dsh
  cd /opt/dsh && sudo ./install.sh
  dsh web --no-open

EOF
