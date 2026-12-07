#!/usr/bin/env bash
#
# repack-dsh-linux-cross.sh —— 在 Windows 上重打包 dsh 的 linux-x64（glibc）离线包
#
# 用法（Git Bash 中执行；Linux/macOS 上执行时自动透传给原版 repack-dsh.sh）：
#   ./repack-dsh-linux-cross.sh                 # 打最新 stable 通道（npm 的 latest tag）
#   ./repack-dsh-linux-cross.sh alpha           # 打最新 alpha 通道
#   ./repack-dsh-linux-cross.sh 0.1.6-alpha.2   # 打指定版本
#   ./repack-dsh-linux-cross.sh --slim alpha    # 顺便摘掉 libreoffice 大包（wasm + linux 原生）
#   ./repack-dsh-linux-cross.sh --official      # 改用官方 registry（默认淘宝源）
#   ./repack-dsh-linux-cross.sh --check         # 只查询 npm 上的版本情况，不打包
#
# 为什么能跨平台：
#   npm 用 --os/--cpu/--libc 覆盖"选装哪个平台的原生模块"，这是 npm 的官方配置项
#   （npm 自己的定义文件里写明 "Override OS of native modules to install"），
#   实测 npm 11.6 / 12 都可用。所以在 Windows 上执行
#     npm install "@deepseek-ai/dsh@版本" --os=linux --cpu=x64 --libc=glibc
#   npm 会按 linux-x64/glibc 选装 node-pty prebuilds、@img/sharp-linux-x64、
#   @koromix/koffi-linux-x64、node-addon-require-builtin-linux-* 等，装出来的
#   依赖树与在真 Linux 机器上 npm install 一致。不需要 WSL / Docker / 管理员权限。
#
# 与 Linux 原版 repack-dsh.sh 的差异：
#   1. Windows 上无法执行 linux 二进制，"dsh --version"的运行校验换成结构校验
#     （.node 数量、关键 linux 原生模块齐全、无绝对路径软链、入口文件存在）；
#   2. 强制 --ignore-scripts：install 脚本若在 win 上跑，会按 win32 平台装错东西；
#      原生模块的预编译件都随包发布，跳过脚本不影响（与 npm 12 默认行为一致）；
#   3. tar.gz 用 Windows 自带 tar.exe（bsdtar）打包，再用 fix-tar-mode.mjs 把
#      install.sh 的权限位修成 0755，保证离线机上 sudo ./install.sh 可用；
#   4. 产物仍叫 dsh-offline-<版本>[-slim]-linux-x64.tar.gz，与 Linux 原版一致。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTALL_SH="$SCRIPT_DIR/install.sh"
FIX_MODE_JS="$SCRIPT_DIR/fix-tar-mode.mjs"

# ---------- 在真 Linux（或 macOS 只能打 darwin 包，直接拒绝）上就跑原版 ----------
if [ "$(uname -s)" = "Linux" ]; then
  exec bash "$SCRIPT_DIR/repack-dsh.sh" "$@"
fi

# ---------------- 参数解析 ----------------
SPEC=""
SLIM=0
CHECK=0
REGISTRY="${DSH_NPM_REGISTRY:-https://registry.npmmirror.com}"
for arg in "$@"; do
  case "$arg" in
    --check)    CHECK=1 ;;
    --slim)     SLIM=1 ;;
    --official) REGISTRY="https://registry.npmjs.org/" ;;
    --taobao)   REGISTRY="https://registry.npmmirror.com" ;;
    --registry=*) REGISTRY="${arg#--registry=}" ;;
    -h|--help)
      awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "${BASH_SOURCE[0]}"
      exit 0 ;;
    -*) echo "未知参数：$arg（可用：--slim / --check / --official / --taobao / --registry=URL）" >&2; exit 1 ;;
    *)  SPEC="$arg" ;;
  esac
done
[ -n "$SPEC" ] || SPEC="latest"

OUT_DIR="${OUT_DIR:-$SCRIPT_DIR}"

# ---------------- 只查询版本 ----------------
if [ "$CHECK" -eq 1 ]; then
  echo "本地已打好的包："
  for f in "$OUT_DIR"/dsh-offline-*-linux-x64.tar.gz; do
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

# 暂存目录放本地盘（USERPROFILE 通常指向 C:；网络盘上 npm 安装会慢很多）
if [ -n "${STAGE_DIR:-}" ]; then
  STAGE="$STAGE_DIR"
elif [ -n "${USERPROFILE:-}" ] && command -v cygpath >/dev/null 2>&1; then
  STAGE="$(cygpath -u "$USERPROFILE")/dsh-linux-stage"
else
  STAGE="$HOME/dsh-linux-stage"
fi

warn_if_network() {
  local p="$1" label="$2" win drive t
  win="$(cygpath -w "$p" 2>/dev/null || echo "$p")"
  case "$win" in
    \\\\*) echo "  ! $label 在 UNC 网络路径（$win）上，会明显变慢" >&2; return 0 ;;
  esac
  drive="$(printf '%s' "$win" | cut -c1)"
  t="$(wmic logicaldisk where "DeviceID='$drive:'" get DriveType 2>/dev/null \
        | tr -d ' \r' | grep -E '^[0-9]+$' | head -1 || true)"
  if [ "$t" = "4" ]; then
    echo "  ! $label 在网络驱动器 $drive: 上，会明显变慢；可用 STAGE_DIR / OUT_DIR 指到本地盘" >&2
  fi
  return 0
}

# ---------------- 环境检查 ----------------
command -v node >/dev/null 2>&1 || { echo "错误：未找到 node" >&2; exit 1; }
command -v find >/dev/null 2>&1 || { echo "错误：未找到 find（请在 Git Bash 中运行本脚本）" >&2; exit 1; }
[ -f "$INSTALL_SH" ] || { echo "错误：找不到 $INSTALL_SH，请确认它和本脚本在同目录" >&2; exit 1; }
[ -f "$FIX_MODE_JS" ] || { echo "错误：找不到 $FIX_MODE_JS，请确认它和本脚本在同目录" >&2; exit 1; }

# bsdtar：Windows 自带（Win10 1803+）；Git Bash 自带的 GNU tar 写不了 zip，但写 tar 没问题，
# 这里统一用系统 tar.exe 保证行为一致
BSDTAR="/c/Windows/System32/tar.exe"
if [ -x "$BSDTAR" ]; then
  TAR="$BSDTAR"
else
  command -v tar >/dev/null 2>&1 || { echo "错误：未找到 tar" >&2; exit 1; }
  TAR="$(command -v tar)"
fi

# npm 必须支持 --os/--cpu/--libc 覆盖（npm 11.6+ / 12 均有，见下方检查）
if ! npm config list -l 2>/dev/null | grep -qE '^\s*os = '; then
  echo "错误：当前 npm 不支持 --os/--cpu/--libc 平台覆盖（npm config 里没有 os 配置项）" >&2
  echo "      请升级 npm：npm install -g npm@latest，或使用 Node.js 24+" >&2
  exit 1
fi

echo "打包机：$(node -p 'process.platform + "-" + process.arch') / Node.js $(node -p 'process.versions.node') / npm $(npm -v 2>/dev/null | tail -1)"
echo "目标平台：linux-x64 (glibc)"
echo "registry：$REGISTRY"
echo "暂存目录：$STAGE"
warn_if_network "$STAGE" "暂存目录"
warn_if_network "$OUT_DIR" "产物目录"
echo "目标版本：@deepseek-ai/dsh@$SPEC"
echo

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

echo "正在安装依赖（约 500 个包，需几分钟）..."
echo "  npm install @deepseek-ai/dsh@$SPEC --os=linux --cpu=x64 --libc=glibc --ignore-scripts"
npm install "@deepseek-ai/dsh@$SPEC" \
  --os=linux --cpu=x64 --libc=glibc \
  --ignore-scripts --no-audit --no-fund --registry="$REGISTRY" 2>&1 | tail -5

# ---------------- 可选瘦身 ----------------
# 注意：绝不能用 `npm install --omit=optional` 代替，那会连带干掉
# node-pty / sharp / koffi 等平台原生模块，包直接不能用。
if [ "$SLIM" -eq 1 ]; then
  SLIM_PKGS=(
    "node_modules/@deepseek-ai/libreoffice-kit-wasm"
    "node_modules/@deepseek-ai/libreoffice-kit-linux-x64"
  )
  found=0
  for pkg in "${SLIM_PKGS[@]}"; do
    if [ -d "$pkg" ]; then
      echo "  --slim：摘除 $pkg（$(du -sh "$pkg" | cut -f1)）"
      rm -rf "$pkg"
      found=1
    fi
  done
  [ "$found" -eq 1 ] || echo "  --slim：本版本没有可摘的 libreoffice 包，跳过"
fi

# ---------------- 校验（结构校验，无法在 win 上执行 linux 二进制）----------------
VERSION="$(node -p "require('./node_modules/@deepseek-ai/dsh/package.json').version")"
SUFFIX=""
[ "$SLIM" -eq 1 ] && SUFFIX="-slim"
OUT="$OUT_DIR/dsh-offline-${VERSION}${SUFFIX}-linux-x64.tar.gz"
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

# 2. 关键 linux-x64 原生模块必须到位（防止误装成 win32 平台）
check_native() {
  # $1 = 描述，$2 = 包目录（用 find 递归找，.node 常放在 prebuilds/ lib/ 子目录下）
  local desc="$1" dir="$2" hit
  hit="$(find "$dir" -name '*.node' 2>/dev/null | head -1 || true)"
  if [ -z "$hit" ]; then
    echo "  ✗ 缺少 linux-x64 原生模块：$desc（$dir 下无 .node）" >&2
    fail=1
  fi
}
check_native "node-pty prebuilds (linux-x64)" "node_modules/node-pty/prebuilds/linux-x64"
check_native "sharp"                        "node_modules/@img/sharp-linux-x64"
check_native "koffi"                        "node_modules/@koromix/koffi-linux-x64"
check_native "node-addon-require-builtin"   "node_modules/node-addon-require-builtin-linux-x64-gnu"
check_native "node-addon-system"            "node_modules/@deepseek-ai/node-addon-system-linux-x64"
[ "$fail" -eq 0 ] && echo "  ✓ linux-x64 关键原生模块齐全"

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

# 5. 入口文件存在
ENTRY="node_modules/@deepseek-ai/dsh/lib/bin.js"
if [ -f "$ENTRY" ]; then
  echo "  ✓ dsh 入口文件存在"
else
  echo "  ✗ 找不到 $ENTRY" >&2; fail=1
fi

[ "$fail" -eq 0 ] || { echo; echo "校验未通过，已中止打包。暂存目录：$STAGE" >&2; exit 1; }

echo "  ! 注：win 上无法执行 linux 二进制，<dsh --version> 运行校验已由上述结构校验代替；"
echo "    首次部署前建议在任一 linux 机器上解压跑一遍 install.sh + dsh --version"

# ---------------- 打包 ----------------
cp "$INSTALL_SH" "$STAGE/install.sh"

echo
echo "正在压缩（约 500MB，请耐心等待）..."
rm -f "$OUT"
PART="$STAGE/dsh-offline.part.tar"
# 1) bsdtar 先打未压缩 tar
"$TAR" -cf "$PART" -C "$STAGE" package.json package-lock.json install.sh node_modules
# 2) Windows 下 chmod 不生效，直接改 tar 头里 install.sh 的权限位为 0755。
#    注意：node 无法从 UNC 网络路径加载脚本，所以先把 helper 复制到本地暂存目录再运行
cp "$FIX_MODE_JS" "$STAGE/fix-tar-mode.mjs"
( cd "$STAGE" && node fix-tar-mode.mjs dsh-offline.part.tar install.sh 0755 )
# 3) gzip（用 node 流式压缩，避免依赖外部 gzip）
node -e '
  const z = require("node:zlib"), fs = require("node:fs");
  fs.createReadStream(process.argv[1])
    .pipe(z.createGzip({ level: 9 }))
    .pipe(fs.createWriteStream(process.argv[2]))
    .on("finish", () => console.log("gzip 完成"));
' "$PART" "$OUT" 2>&1 | tail -1
rm -f "$PART"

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