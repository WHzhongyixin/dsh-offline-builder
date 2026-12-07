# dsh 离线打包工具

独立维护的 [DeepSeek Harness (dsh)](https://github.com/deepseek-ai/deepseek-harness) 离线分发脚本集。这些脚本**不属于 dsh 源码仓库**，只做一件事：把已发布的 npm 包 `@deepseek-ai/dsh` 连同它的完整依赖树装成一个可以搬到离线机器的压缩包。

## 这是什么，不是什么

- **是**：`@deepseek-ai/dsh@<spec>` 的完整闭包（含 linux-x64/glibc 原生模块）→ `dsh-offline-<版本>[-slim]-linux-x64.tar.gz` + `install.sh`。
- **不是**：dsh 的源码构建；也**不是** Electron 桌面安装包。dsh 桌面壳只发行 Windows/macOS，Linux 上 dsh 的产品形态是 Web UI（`dsh web`），浏览器打开即可。

## 脚本一览

| 脚本 | 运行环境 | 用途 |
|---|---|---|
| `repack-dsh.sh` | linux-x64 | 原生打包：`npm install` 完整依赖 → 校验原生模块/软链 → 压缩 |
| `repack-dsh-linux-cross.sh` | Windows (Git Bash) / macOS | 交叉打包：用 `npm --os=linux --cpu=x64 --libc=glibc` 选平台原生模块，在 Windows 上产出 linux 包；在真 Linux 上运行时自动转交给 `repack-dsh.sh` |
| `repack-dsh-win.sh` | Windows | 打包 Windows 离线包（`install.cmd`） |
| `install.sh` / `install.cmd` | 目标机 | 校验 Node 版本、修复 node-pty 预编译件可执行位、生成 `dsh` 启动器 |
| `fix-tar-mode.mjs` | Windows | Windows `tar.exe` 打出的包会把 `install.sh` 权限位写成 0644，用它改成 0755 |

## 快速开始

### A. GitHub Actions（推荐）

在真 Linux 上打包，原生模块由 Linux 侧 `npm install` 产生，不用赌 `--os/--libc` 覆盖是否与目标机一致。

Actions → **Build Linux offline bundle** → Run workflow：

| 输入 | 说明 |
|---|---|
| `spec` | `@deepseek-ai/dsh` 的 dist-tag 或精确版本，如 `alpha`、`0.2.3-alpha.4`。**留空即打 `alpha`** |
| `slim` | 是否摘掉 186 MB 的 LibreOffice WASM 包（摘掉后文档预览不可用） |
| `registry` | `npmmirror`（默认，国内快）或 `npmjs`（官方源） |
| `node_version` | 打包机 Node 主版本，默认 `26`（与目标机一致；目标机仍需满足 `^24.22.3 \|\| >=26.13.1`） |

产物为 artifact `dsh-offline-linux-x64`，内含 `dsh-offline-*.tar.gz` 与 `install.sh`（保留 90 天）。

```sh
gh workflow run build-linux-offline.yml -R <owner>/dsh-offline-builder -f spec=0.2.3-alpha.4
gh run watch -R <owner>/dsh-offline-builder
gh run download <run-id> -R <owner>/dsh-offline-builder -n dsh-offline-linux-x64 -D ./out
```

### B. 本机 Linux

```sh
chmod +x repack-dsh.sh install.sh
./repack-dsh.sh alpha            # 最新 alpha
./repack-dsh.sh 0.2.3-alpha.4    # 指定版本
./repack-dsh.sh --slim alpha     # 瘦身
./repack-dsh.sh --check          # 只看 npm 上的版本情况，不打包
```

### C. Windows 交叉打 Linux 包

Git Bash 里跑，产物与 Linux 原生一致（原生模块按 `--os=linux --cpu=x64 --libc=glibc` 选）：

```sh
./repack-dsh-linux-cross.sh alpha
./repack-dsh-linux-cross.sh --slim 0.2.3-alpha.4
```

要求 npm 支持平台覆盖参数（npm 11.6+/12，Node 24 自带）。暂存目录建议放本地盘（`STAGE_DIR`/`OUT_DIR` 可覆盖），网络盘上会明显变慢。

## 目标机安装

```sh
sudo mkdir -p /opt/dsh
sudo tar xzf dsh-offline-<版本>-linux-x64.tar.gz -C /opt/dsh
cd /opt/dsh && sudo ./install.sh        # 换安装位置：PREFIX=~/.local/bin ./install.sh
dsh web
```

要求目标机已有 Node：`^24.22.3 || >=26.13.1`（包内**不含** Node 运行时；该范围与包内 `@deepseek-ai/dsh` 声明的 engines 一致）。

## 兼容性与体积

- 目标平台：linux-x64 / **glibc**。Alpine（musl）不支持。
- Ubuntu 20.04（glibc 2.31）可用；Node 24 官方 linux-x64 二进制要求 glibc ≥ 2.28。
- CI 打包机为 `ubuntu-22.04`（GitHub 已下线 20.04 runner）。各原生模块均为项目预编译产物，不依赖打包机 glibc 版本。
- 完整包约 210–230 MB（Office 预览走 LibreOffice WASM）；`--slim` 摘掉后约 50–60 MB，但文档预览不可用。
- 校验由脚本自己做：原生模块数量、绝对路径软链、断链、`dsh --version` 可执行。CI 额外校验包内入口与 `install.sh`。

## 目录

- `docs/offline-deploy-linux.md` — Linux 离线部署说明（含 npx/npm 版本差异、体积变化来由）
- `docs/offline-deploy-windows.md` — Windows 离线部署说明
