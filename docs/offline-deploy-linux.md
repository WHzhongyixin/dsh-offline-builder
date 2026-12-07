# DeepSeek Harness (dsh) 离线部署说明

**结论：可以。** 已在本机制作好离线包并完成断网端到端验证，另附重打包脚本供后续跟进版本。

---

## 1. 关于 `npx` 和版本

README 里的 `npx @deepseek-ai/dsh web` 是**直接从 npm registry 拉包**，和 GitHub 仓库源码无关。

- `npx` 做的事：查 npm registry → 下载 `@deepseek-ai/dsh` 及其约 500 个依赖 → 执行。
- 仓库源码那条路径（`git clone` + `pnpm install` + `pnpm run build`）是给**改代码**的人用的，普通使用不需要。

### 1.1 `npx` 装的是哪个版本

`npx` 不带版本号时解析 npm 的 **`latest` tag**。截至 2026-09-18：

| 来源 | 版本 | 发布时间 |
|---|---|---|
| **npm `latest`**（即 `npx` 默认拿到的） | **0.1.5-rc.2** | 2026-09-10 |
| npm `next` | 0.1.5-rc.2 | 2026-09-10 |
| **npm `alpha`** | **0.1.6-alpha.2** | 2026-09-17 |
| **GitHub master**（commit `ddefc45`） | **0.1.6-alpha.2** | 2026-09-17 |

**结论：不是内容落后，是 tag 通道的差异。**

最新的 `0.1.6-alpha.2` **已经发布在 npm 上**，只是挂在 `alpha` 标签下。GitHub master 并没有 npm 上还没有的东西。所以：

- 想跟随 GitHub master → 用 `alpha` tag；
- 想要相对稳的 → 用 `latest`（= `npx` 的默认行为）。

指定版本或通道：

```sh
npx @deepseek-ai/dsh@alpha web        # 最新 alpha
npx @deepseek-ai/dsh@0.1.5-rc.2 web   # 锁定具体版本
```

---

## 2. 已生成的离线包

| 文件 | 版本 | 大小 | SHA256（前 16 位） |
|---|---|---|---|
| `dsh-offline-0.1.5-rc.2-linux-x64.tar.gz` | 0.1.5-rc.2 | 51 MB | `56a077dc51fa2cdd` |
| `dsh-offline-0.1.6-alpha.2-linux-x64.tar.gz` | 0.1.6-alpha.2 | 107 MB | `2dd8ba7a1ef0e198` |
| `dsh-offline-0.1.6-alpha.2-slim-linux-x64.tar.gz` | 0.1.6-alpha.2（瘦身） | 54 MB | `8dda64a7897c8d6d` |

全部为 **linux-x64 / glibc**，且都通过了断网启动验证。

### 关于 0.1.6-alpha.2 的体积

从 51 MB 涨到 107 MB，原因是该版本新增了依赖 **`@deepseek-ai/libreoffice-kit-wasm`（单包 186 MB，解压后）**，用于文档预览（LibreOffice 的 WASM 构建）。这是上游的真实变更，不是打包问题。

`-slim` 版本把它摘掉了，解压后 293 MB（完整版 479 MB）。已验证**能正常启动并打开 Web UI**；但文档预览功能本身没有验证，打开 Office 文档时可能不可用。**如果不确定，用完整版。**

---

## 3. 离线机器上怎么用

### 第 1 步：传到离线机

```sh
scp dsh-offline-<版本>-linux-x64.tar.gz user@离线机器:/tmp/
```

### 第 2 步：解压并安装

```sh
sudo mkdir -p /opt/dsh
sudo tar xzf /tmp/dsh-offline-<版本>-linux-x64.tar.gz -C /opt/dsh
cd /opt/dsh
sudo ./install.sh
```

`install.sh` 会：校验 Node.js 版本（要求 `^24.22.3 || >=26.13.1`，不满足直接报错）→ 修复 `node-pty` 预编译件可执行位 → 在 `/usr/local/bin/dsh` 生成启动器。

换安装位置：`PREFIX=~/.local/bin ./install.sh`

### 第 3 步：验证

```sh
dsh --version        # 应输出对应版本号
dsh web --no-open    # 启动 Web UI，默认 http://127.0.0.1:3080
```

浏览器打开终端打印的那个带 token 的 URL。

---

## 4. 后续重新打包最新版

用同目录下的 **`repack-dsh.sh`**，在**联网的 linux-x64 机器**上执行：

```sh
./repack-dsh.sh                 # 打最新 latest（当前 = 0.1.5-rc.2）
./repack-dsh.sh alpha           # 打最新 alpha（当前 = 0.1.6-alpha.2）
./repack-dsh.sh 0.1.6-alpha.2   # 打指定版本
./repack-dsh.sh --slim alpha    # 顺便摘掉 186MB 的 wasm 包
./repack-dsh.sh --check         # 只查版本情况，不打包
```

脚本流程：建暂存目录 → `npm install @deepseek-ai/dsh@<版本>` → 校验 → 打包 → 输出 SHA256。

### 内置的四项校验

打包前会检查，任一不过就中止：

1. **原生模块齐全** —— 数 `.node` 文件，为 0 说明依赖树不完整；
2. **无绝对路径软链** —— 这类软链指向打包机路径，搬到离线机会全断；
3. **无断链**；
4. **`dsh` 入口可执行**。

产物命名自动带版本号，不会互相覆盖。

### 为什么不用 `npm install --omit=optional` 瘦身

`libreoffice-kit-wasm` 确实是 `libreoffice-kit` 的 optionalDependency，但**平台原生模块（`node-pty`、`@img/sharp-linux-x64`、`@koromix/koffi-linux-x64`、`node-addon-require-builtin-linux-x64-gnu`）也都是 optional 的**。加 `--omit=optional` 会把它们一并干掉，包直接不可用。所以 `--slim` 只用 `rm -rf` 精确摘除单个包。

---

## 5. 验证结果

在**断网命名空间**（`unshare -rn`，DNS 与出网均不可用）中逐个验证：

| 包 | 解压 | 断网启动 | HTTP 请求 |
|---|---|---|---|
| 0.1.5-rc.2 | ✓ | ✓ | 200 / 27724 字节 |
| 0.1.6-alpha.2 | ✓ | ✓ | 200 / 31252 字节 |
| 0.1.6-alpha.2-slim | ✓ | ✓ | 200 / 31252 字节 |

另外验证过：

- 全新 `DSH_HOME` 自举成功，自动建立依赖软链；
- 符号链接断链 0 条；
- 安装目录从 `/opt/stage` 搬到 `/tmp/final/dsh` 后功能正常，软链自动指向新位置。

**关键点：`DSH_HOME`（默认 `~/.dsh`）不需要打包。** 它首次启动时自动生成，里面的 `profiles/node_modules` 是指向**安装目录**的绝对软链，会随安装位置自动重建。不要拷贝旧的 `~/.dsh`。

---

## 6. 注意事项

### 6.1 平台必须匹配

包里的原生模块是按 **linux-x64 + glibc** 选的：

| 原生模块 | 作用 |
|---|---|
| `node-pty` | 终端 PTY（含 linux-x64 / arm64 / macOS / Windows 全套预编译件） |
| `@img/sharp-linux-x64` | 图片处理，**仅 x64 glibc** |
| `@koromix/koffi-linux-x64` | FFI |
| `@deepseek-ai/node-addon-system-linux-x64` | 系统调用 |
| `node-addon-require-builtin-linux-x64-gnu` | **仅 x64 glibc** |

目标是 **Alpine/musl** 或 **arm64** 的话这个包不能用，需要在对应平台上重打包。`repack-dsh.sh` 会拒绝在非 linux-x64 上运行。

### 6.2 Node.js 版本

要求 `^24.22.3 || >=26.13.1`，即 **24.22.3+ 或 26.13.1+**。24.22.2 及更早、以及 25.x 都不行。

### 6.3 ⚠️ 运行时仍需访问模型 API

最容易被忽略的一点：**dsh 本身能离线跑起来，但它是 LLM agent，干活时要调模型 API。**

断网机器上页面能打开，一发消息就会失败。需要满足以下之一：

- 能访问 `api.deepseek.com`；
- 走内网网关：`export DEEPSEEK_BASE_URL=https://内网地址/v1`；
- 走 HTTP 代理：`export HTTPS_PROXY=http://proxy.内网:8080`。

API key：

```sh
export DEEPSEEK_API_KEY=sk-xxxx
```

这些也可写进 `$DSH_HOME/.env`（即 `~/.dsh/.env`）。

注意：**DSH 不支持 SOCKS 代理**，`socks5://` 会被跳过并转为直连，要指向代理软件的 HTTP 端口。企业代理做 TLS 拦截时需要 `NODE_EXTRA_CA_CERTS=/path/to/ca.pem`。

### 6.4 插件管理需要网络

`dsh plugin add <包名>` 背后转发给 `pnpm` 安装，**需要联网**或自建私有源。基础的 `dsh web` 不受影响。

---

## 7. 文件清单

| 文件 | 用途 |
|---|---|
| `dsh-offline-*.tar.gz` | 离线包，传到离线机 |
| `install.sh` | 离线安装脚本（已包含在 tar 包内，此处留一份便于查看） |
| `repack-dsh.sh` | 重打包脚本，联网机上跑 |
| `dsh-离线部署.md` | 本文档 |
