#!/bin/sh
# DeepSeek Harness (dsh) 离线安装脚本
#
# 用法：把本压缩包解压到目标目录后，在该目录内执行
#     ./install.sh              # 默认把 dsh 命令装到 /usr/local/bin
#     PREFIX=~/.local/bin ./install.sh
#
# 本脚本不联网，只做三件事：校验 node 版本、修复可执行位、生成 dsh 启动器。

set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
ENTRY="$HERE/node_modules/@deepseek-ai/dsh/lib/bin.js"
PREFIX="${PREFIX:-/usr/local/bin}"

# ---- 1. 校验 node ----
if ! command -v node >/dev/null 2>&1; then
  echo "错误：找不到 node，请先安装 Node.js 24.22.3+ 或 26.13.1+" >&2
  exit 1
fi

NODE_VER=$(node -p 'process.versions.node')
if ! node -e '
  const [maj, min, patch] = process.versions.node.split(".").map(Number);
  const ok = (maj === 24 && (min > 22 || (min === 22 && patch >= 3)))
    || (maj === 26 && (min > 13 || (min === 13 && patch >= 1)))
    || maj > 26;
  process.exit(ok ? 0 : 1);
'; then
  echo "错误：Node.js 版本为 $NODE_VER，dsh 要求 ^24.22.3 || >=26.13.1" >&2
  exit 1
fi
echo "Node.js $NODE_VER 通过"

# ---- 2. 校验平台 ----
PLATFORM=$(node -p 'process.platform + "-" + process.arch')
if [ "$PLATFORM" != "linux-x64" ]; then
  echo "警告：本离线包是为 linux-x64 (glibc) 构建的，当前平台是 $PLATFORM，原生模块可能无法加载" >&2
fi

# ---- 3. 校验入口存在 ----
if [ ! -f "$ENTRY" ]; then
  echo "错误：找不到 $ENTRY，请确认已在解压后的目录内执行本脚本" >&2
  exit 1
fi

# ---- 4. 修复 node-pty 预编译件的可执行位（某些解压工具会丢掉，例如 zip）----
for helper in "$HERE"/node_modules/node-pty/prebuilds/*/spawn-helper; do
  if [ -e "$helper" ]; then chmod 755 "$helper"; fi
done

# ---- 5. 生成 dsh 启动器 ----
LAUNCHER="$PREFIX/dsh"
mkdir -p "$PREFIX" 2>/dev/null || true

if [ -w "$PREFIX" ]; then
  cat > "$LAUNCHER" <<EOF
#!/bin/sh
exec node "$ENTRY" "\$@"
EOF
  chmod 755 "$LAUNCHER"
  echo "已安装启动器：$LAUNCHER"
  echo
  echo "验证：dsh --version"
else
  echo "无权限写入 $PREFIX，请改用： PREFIX=~/.local/bin ./install.sh" >&2
  exit 1
fi

cat <<EOF

安装完成。接下来：

  dsh --version          # 应输出 0.1.5-rc.2
  dsh web --no-open      # 启动 Web UI，默认 http://127.0.0.1:3080

模型调用所需的 API key 与内网地址（如需）：

  export DEEPSEEK_API_KEY=sk-xxxx
  export DEEPSEEK_BASE_URL=https://内网网关/v1     # 可选
  export HTTPS_PROXY=http://proxy.内网:8080        # 可选

EOF
