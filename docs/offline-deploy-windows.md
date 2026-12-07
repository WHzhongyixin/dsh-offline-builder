# DeepSeek Harness (dsh) 离线部署说明 — Windows x64

**结论：可以。** 已在 win-x64 上制作好离线包并完成端到端验证，另附重打包脚本供后续跟进版本。

与 Linux 线（`dsh-离线部署.md`）走的是**同一条 npm 路线**：`npx` 背后就是 npm registry 上的包，
跟 GitHub 源码无关，所以离线方案本质是「把 npm 依赖树装出来打包」。Windows 版只是换了打包机和目标平台。

---

## 1. 已生成的离线包

| 文件 | 版本 | 大小 | SHA256 |
|---|---|---|---|
| `dsh-offline-0.1.5-rc.2-win-x64.zip` | 0.1.5-rc.2 | 65 MB | `86bad5f94f4b4bc62a4a450369f5974f7f7467a02f0dc2372479747b13ff9f71` |
| `dsh-offline-0.1.6-alpha.2-win-x64.zip` | 0.1.6-alpha.2 | 180 MB | `0e67cc6abaf7205ab5d8c6bbd18eb90b0b6f80d085cc16a0ba551e99d8cec24d` |
| `dsh-offline-0.1.7-alpha.2-win-x64.zip` | 0.1.7-alpha.2 | 191 MB | `f2c4fb7f3dd4dcc698ec329a6d8ce3f021ef4aeeb4ff2a26750e11717e5ac3e7` |

版本通道（截至 2026-09-23）：

| tag | 版本 | 说明 |
|---|---|---|
| `latest` | 0.1.5-rc.2 | `npx @deepseek-ai/dsh web` 默认拿到的 |
| `next` | 0.1.5-rc.3 | |
| `alpha` | **0.1.7-alpha.2** | 最新 |

### 体积说明

`0.1.5-rc.2` 只有 65 MB，`0.1.6` 起涨到 180 MB 以上，根因是**文档预览组件**：
`0.1.6-alpha.2` 引入了 `@deepseek-ai/libreoffice-kit-win32-x64`（原生包，体积很大）。
Linux 线是同样的涨幅（51 MB → 107 MB），只是那边拿到的是 wasm 版而非原生版。

这是上游的真实版本差异，不是打包问题。若确实不需要文档预览，可用 `--slim` 摘掉（见 §4）。

---

## 2. 离线机器上怎么用

### 前提

- 目标机是 **Windows x64**；
- 目标机已装 **Node.js 24.22.3+ 或 26.13.1+**（`node -v` 自查）。这是唯一的额外前提，
  跟 Linux 线一样——离线包本身不含 Node 运行时；
- 解压工具：Windows 资源管理器右键解压即可（Win10 1803+ 自带 `tar` 也行）。

### 第 1 步：解压

把 zip 拷到离线机，解压到**任意目录**（路径可变，包内没有任何绝对路径依赖）：

```
C:\dsh\            ← 例如
  ├─ install.cmd
  ├─ package.json
  ├─ package-lock.json
  └─ node_modules\
```

### 第 2 步：运行 install.cmd

在该目录内双击 `install.cmd`（或在 cmd 里执行）。它会：

1. 校验 Node.js 版本（要求 `^24.22.3 || >=26.13.1`，不满足直接报错）；
2. 校验平台是否为 win32-x64；
3. 校验入口文件存在；
4. 生成启动器 `dsh.cmd`。

> `install.cmd` 的输出是**英文**的。这不是偷懒：`cmd.exe` 用 OEM 代码页（本机 936/GBK）
> 解析 `.cmd` 文件，UTF-8 中文会被解析成乱码并**直接导致脚本语法错误**
> （加 BOM 也无效，已实测）。而 `.cmd` 里 `if` 块内的括号和 `^` 同样会破坏解析。
> 所以该脚本刻意保持纯 ASCII、且 echo 文本里不含括号。中文说明就本文档。

### 第 3 步：验证

```bat
dsh.cmd --version        :: 应输出对应版本号，例如 0.1.7-alpha.2
dsh.cmd web              :: 启动 Web UI，默认 http://127.0.0.1:3080
```

浏览器打开终端打印的那个带 token 的 URL。

想在任意目录直接敲 `dsh`，把包目录加进用户 PATH：

```bat
setx PATH "%PATH%;C:\dsh"
```

（`setx` 写用户级环境变量，新开终端才生效。注意它会把当前 PATH 整体固化，别在 PATH 特别长时用。）

---

## 3. 验证结果

在打包机（Windows x64 / Node 24）上，每个包**各自**解压到全新目录、
走完整安装流程验证：

| 项目 | 0.1.5-rc.2 | 0.1.6-alpha.2 | 0.1.7-alpha.2 |
|---|---|---|---|
| zip 解压到全新目录 | ✓ 1m17s | ✓ 3m39s | ✓ 2m59s |
| `install.cmd` | ✓ 三项校验通过，启动器生成 | ✓ 同左 | ✓ 同左 |
| `dsh.cmd --version` | ✓ `0.1.5-rc.2` | ✓ `0.1.6-alpha.2` | ✓ `0.1.7-alpha.2` |
| `dsh.cmd web` 启动 | ✓ 监听 `127.0.0.1:3080` | ✓ 同左 | ✓ 同左 |
| HTTP 请求 | ✓ 200 / 27660 字节 | ✓ 200 / 31188 字节 | ✓ 200 / 32959 字节 |
| 全新 `DSH_HOME` 自举 | ✓ | ✓ | ✓ |
| 包内断链 / 绝对路径链接 | ✓ 0 条 | ✓ 0 条 | ✓ 0 条 |
| 四项打包校验 | ✓ 全过 | ✓ 全过 | ✓ 全过（原生模块 12 个） |
| `node-pty` 真实创建 PTY | —（未单独测） | ✓ conpty 正常回显 | —（未单独测） |

> **解压工具建议**：同一个包，Git Bash 的 `unzip` 要 3m39s，Windows 自带的
> `tar -xf` 只要 1~3 分钟——差在 unzip 对十五万个碎文件的开销上。离线机上用
> `tar -xf 包名.zip` 或第三方解压软件都行，纯资源管理器右键解压也够用，只是慢些。

> **`node-pty` 只在 0.1.6-alpha.2 上实测过**。三个版本依赖的 node-pty 版本相同
> （`1.2.0-beta.15`），且安装方式一致，故未逐一重复测试。

最后一项值得单独说：npm 12 默认**拦截 install scripts**，安装时会警告
`node-pty`、`koffi`、`@deepseek-ai/dsh-subprocess-local` 等包的 install/postinstall 被跳过。
实测**不影响使用**——这些原生模块的预编译件是随包发布的，不依赖安装时构建。
`node-pty` 实测能正常 spawn PTY。

### 未验证

- **真实模型调用**。所有验证都止于「UI 能打开」，没有真正发消息跑通端到端 agent 流程。
- **目标离线机的实际环境**。Windows 版本、`node -v` 都没拿到具体值。本次验证在
  Server 2019 上做的，Win10/11 预期无差异，但没实测。
- **文档预览功能**（libreoffice 原生包）没验证；`--slim` 版更是只验证了能启动。
  所以默认推荐完整版。

---

## 4. 后续重新打包

用同目录下的 **`repack-dsh-win.sh`**，在**联网的 win-x64 机器**上、用 **Git Bash** 执行：

```sh
./repack-dsh-win.sh                 # 打最新 latest（当前 = 0.1.5-rc.2）
./repack-dsh-win.sh alpha           # 打最新 alpha（当前 = 0.1.7-alpha.2）
./repack-dsh-win.sh 0.1.7-alpha.2   # 打指定版本
./repack-dsh-win.sh --slim alpha    # 顺便摘掉 libreoffice 原生包
./repack-dsh-win.sh --reuse alpha   # 复用上次暂存目录，跳过安装（调试/重压时用）
./repack-dsh-win.sh --check         # 只查版本情况，不打包
./repack-dsh-win.sh --official      # 改用官方 registry（默认淘宝源）
```

脚本流程：建暂存目录 → `npm install @deepseek-ai/dsh@<版本>` → 校验 → 打 zip → 输出 SHA256。

默认 registry 是**淘宝源**（`https://registry.npmmirror.com`，本机实测完整且快）。
已核对过 `alpha` 通道及 `@img/sharp-win32-x64`、`@koromix/koffi-win32-x64`、
`@deepseek-ai/libreoffice-kit-win32-x64` 等平台包在淘宝源上版本与官方源一致。
可用 `--official` 切回官方源，或用 `--registry=URL` 指定私有源。

### 内置的五项校验

任一不过就中止：

1. **原生模块齐全** —— 数 `.node` 文件，为 0 说明依赖树不完整；
2. **关键 win32-x64 原生模块到位** —— node-pty / sharp / koffi / require-builtin，
   防止误打成其它平台的包；
3. **无绝对路径软链** —— 这类软链指向打包机路径，搬到离线机会全断；
4. **无断链**；
5. **`dsh` 入口可执行**。

### 为什么不用 `npm install --omit=optional` 瘦身

`libreoffice-kit` 确实是 optionalDependency，但**平台原生模块（`node-pty`、
`@img/sharp-win32-x64`、`@koromix/koffi-win32-x64`、`node-addon-require-builtin-*`）
也都是 optional 的**。加 `--omit=optional` 会把它们一并干掉，包直接不可用。
所以 `--slim` 只用 `rm -rf` 精确摘除单个包。

---

## 5. 与 Linux 线的差异

| | Linux | Windows |
|---|---|---|
| 产物格式 | `.tar.gz` | `.zip`（资源管理器可直接解压） |
| 安装脚本 | `install.sh` | `install.cmd` |
| 启动器 | `/usr/local/bin/dsh`（绝对路径） | 包根 `dsh.cmd`（用 `%~dp0`，包可随意移动） |
| 软链问题 | npm/pnpm 可能留下指向打包机的绝对软链 | Windows 上 npm 用 `.cmd`/`.ps1` shim，**实测 0 软链** |
| 可执行位 | 需修复 `node-pty` spawn-helper 权限 | 无此概念，不需要 |
| 暂存目录 | 需避开网络盘（pnpm junction 会 EPERM） | 同样要避开网络盘（慢），脚本已处理 |

---

## 6. 坑位清单

1. **Git Bash 的 `$HOME` 未必是本地盘**。打包环境里 `HOME` 曾指向映射的网络驱动器
   （`wmic logicaldisk` 查得 DriveType=4）。脚本若用 `$HOME` 作暂存目录会装到网络盘上，
   又慢又容易出问题。→ 脚本改用 `USERPROFILE`，并在暂存/产物目录位于网络盘时给出警告。

2. **`.cmd` 文件不能用中文**。cmd.exe 按 OEM 代码页解析批处理文件，UTF-8 中文会变乱码
   并触发语法错误；加 BOM 也无效（实测报 `'@echo' 不是内部或外部命令`）。
   → `install.cmd` 保持纯 ASCII。

3. **`if` 块内 echo 文本里的括号和 `^` 会破坏解析**。实测报 `此时不应有 .`。
   → 脚本内 echo 文本一律不含括号，箭头提示改用 `+` / `>=`。

4. **npm 12 默认拦截 install scripts**，安装时有一大段 `npm warn install-scripts` 警告。
   → 实测无影响（预编译件随包发布），不必理会，也别为此加 `--ignore-scripts` 的相反配置。

5. **sharp 的 `.node` 在 `lib/` 子目录**，不在包根；koffi 在 `win32_x64/`，
   require-builtin 在 `prebuilt/`。写校验时别用包根一级的 glob，要用递归查找。

6. **`@deepseek-ai/node-addon-system` 没有 win 平台变体**（其 optionalDependencies 只有
   darwin / linux）。这不是镜像缺失，别误判成淘宝源同步不全。

7. **zip 里没有 `dsh.cmd`**，它是 `install.cmd` 运行时生成的。所以「解压后直接双击
   dsh.cmd」不行，必须先跑一次 `install.cmd`。

8. 打包机磁盘：完整安装约 606 MB，加 zip 180 MB 和解压副本，留出 **2 GB** 余量较稳妥。

---

## 7. 注意事项

### 7.1 运行时仍需访问模型 API

最容易忽略的一点：**dsh 能离线跑起来，但它是 LLM agent，干活时要调模型 API。**
断网机器上页面能打开，一发消息就会失败。需要满足以下之一：

```bat
set DEEPSEEK_API_KEY=sk-xxxx
set DEEPSEEK_BASE_URL=https://内网网关/v1
set HTTPS_PROXY=http://proxy.内网:8080
```

也可写进 `%USERPROFILE%\.dsh\.env`。

注意：**DSH 不支持 SOCKS 代理**，`socks5://` 会被跳过并转为直连，要指向代理软件的 HTTP 端口。
企业代理做 TLS 拦截时需要 `NODE_EXTRA_CA_CERTS=C:\path\to\ca.pem`。

### 7.1.1 Windows 上设代理的三个静默失败坑（实测）

**DSH 读的是环境变量**（`HTTPS_PROXY` / `HTTP_PROXY` / `ALL_PROXY`，大小写都认），
**不读 Windows 的"系统代理"设置**——代理软件里那个开关只写 Internet 选项，命令行工具看不到。
这一点 Linux 和 Windows 没有区别，所以 Linux 上成功的那套变量，Windows 上也应该是同一套。
但 Windows 的 shell 容易把变量设坏，而且**坏掉的方式都是静默的**——不报错，只是直连。

用 DSH 自己的代理解析模块（`@deepseek-ai/dsh-http-proxy`）在 Node 24 上实测：

| 写法 | DSH 实际看到的值 | 结果 |
|---|---|---|
| `set HTTPS_PROXY=http://127.0.0.1:7890` | `http://127.0.0.1:7890` | ✅ 走代理 |
| `set HTTPS_PROXY="http://127.0.0.1:7890"` | `"http://127.0.0.1:7890"`（**带引号**） | ❌ 报 `not a valid URL`，直连 |
| `set HTTPS_PROXY = http://127.0.0.1:7890` | 变量名是 `HTTPS_PROXY `（**尾随空格**） | ❌ 读不到，直连 |
| `socks5://127.0.0.1:7890` | — | ❌ 不支持 SOCKS，直连 |
| `127.0.0.1:7890`（漏 `http://`） | — | ❌ 报 `not a valid URL`，直连 |
| `.env` 文件带 **BOM**（记事本常见） | 第一个变量名变成 `﻿HTTPS_PROXY` | ❌ 读不到，**无任何警告** |
| 只设 `ALL_PROXY` | — | ✅ 走代理 |

**cmd 的 `set` 会把引号一起存进值里**，这跟 Linux 的 `export` 习惯不同，从 Linux 迁移过来时最容易踩。
`set` 的等号两侧也不能有空格。

`.env` 文件则相反：解析器（Node 内置 `util.parseEnv`）**会**剥离匹配的引号、支持 `export ` 前缀和
`#` 注释，所以那里加引号没问题——但**不处理 BOM**，用记事本保存就可能中招。建议用下面这条命令写：

```bat
node -e "const fs=require('fs'),d=process.env.USERPROFILE+'\\.dsh';fs.mkdirSync(d,{recursive:true});fs.writeFileSync(d+'\\.env','HTTPS_PROXY=http://127.0.0.1:7890\nHTTP_PROXY=http://127.0.0.1:7890\n','utf8')"
```

**两条自查命令**（在离线机上，用**和 dsh 同一个** Node 跑）：

```bat
:: 1) 变量到底进没进环境？值里有没有引号？
node -e "console.log(JSON.stringify({HTTPS_PROXY:process.env.HTTPS_PROXY,https_proxy:process.env.https_proxy,HTTP_PROXY:process.env.HTTP_PROXY,ALL_PROXY:process.env.ALL_PROXY},null,2))"

:: 2) .env 有没有 BOM？
node -e "const fs=require('fs'),p=process.env.USERPROFILE+'\\.dsh\\.env';const b=fs.readFileSync(p);console.log(b[0]===0xEF&&b[1]===0xBB&&b[2]===0xBF?'有 BOM，第一个变量会失效':'无 BOM')"
```

被拒绝的代理值会在 dsh 启动时往 stderr 打一行 `dsh: ...; connecting directly`——
**这是"静默直连"而非致命错误**，启动照样成功，所以很容易漏看。

另外：`setx` 设完必须**开新窗口**再启动 dsh；`%DSH_HOME%\.env` 允许写代理变量，
但**项目目录的 `.env` 不允许**——DSH 会直接报错拒绝，因为那个文件会随仓库一起 clone，
不能让仓库决定流量走向。

### 7.1.2 代理不生效时的排查顺序

1. `node -e` 自查（上面第 1 条）——值为 `null` 说明变量压根没设进去，与 dsh 无关；
2. 值里带引号 / 变量名带空格 → 就是 §7.1.1 的坑；
3. 值是 `socks5://` 或没有 `http://` 前缀 → 换掉；
4. 以上都正常，就看 dsh 启动时有没有 `dsh: ... connecting directly` 那行；
5. 仍然不通，再确认代理软件是**真的在监听**那个端口（`netstat -ano | findstr 7890`），
   以及代理软件里有没有把目标域名加进直连规则。

### 7.2 `DSH_HOME` 不要打包

默认在 `%USERPROFILE%\.dsh`，首次启动自动生成。它含指向安装目录的绝对链接，
会随安装位置重建。**搬旧的一搬就断**——别拷贝已有机器的 `.dsh` 过来。

### 7.3 插件管理需要网络

`dsh plugin add <包名>` 背后转发给 `pnpm` 安装，需要联网或自建私有源。
基础的 `dsh web` 不受影响。

---

## 8. 文件清单

| 文件 | 用途 |
|---|---|
| `dsh-offline-<版本>-win-x64.zip` | 离线包，传到离线机 |
| `install.cmd` | 离线安装脚本（已包含在 zip 内，此处留一份便于查看） |
| `repack-dsh-win.sh` | 重打包脚本，联网 win-x64 机 + Git Bash 上跑 |
| `repack-dsh-linux-cross.sh` | **跨平台打包脚本**：在 Windows 上打 linux-x64 包（见 §9） |
| `fix-tar-mode.mjs` | 上面脚本的配套小工具：修补 tar 头里 install.sh 的执行位 |
| `dsh-离线部署-Windows.md` | 本文档 |
| `repack-dsh.sh` / `install.sh` / `dsh-离线部署.md` | Linux 线，见其自身文档 |

---

## 9. 在 Windows 上打 Linux 包（跨平台打包）

**结论：不用 WSL / Docker / 管理员权限，也能在这台 Windows 上打出 linux-x64 离线包。**

场景：打包机只有当前这台 Windows（无 WSL、无 Docker、无管理员权限），但目标离线机是 linux-x64。

### 9.1 为什么能跨平台

npm 的 `--os` / `--cpu` / `--libc` 配置项用于**覆盖"选装哪个平台的原生模块"**
（npm 自带配置定义里写明 `Override OS of native modules to install`），npm 11.6+ / 12 实测可用。
在 Windows 上执行

```sh
npm install "@deepseek-ai/dsh@<版本>" --os=linux --cpu=x64 --libc=glibc --ignore-scripts
```

npm 就会按 **linux-x64 / glibc** 选装 `node-pty` prebuilds（linux-x64）、`@img/sharp-linux-x64`、
`@koromix/koffi-linux-x64`、`node-addon-require-builtin-linux-x64-gnu`、
`@deepseek-ai/node-addon-system-linux-x64` 等。**下载的就是 linux 平台的包**，装出来的
依赖树与真 Linux 机器上 `npm install` 一致（已验证：0.2.0-rc.2 实测 540 个包、15 个
`.node`；其中平台相关模块——sharp / koffi / require-builtin / node-addon-system /
sherpa-onnx——全部是 linux-x64 变体；node-pty 是单包附全平台 prebuilds，Linux 上装
的也是同一套；libreoffice 拿到 wasm 版，与 Linux 线一致）。

### 9.2 用法（Git Bash）

```sh
./repack-dsh-linux-cross.sh                 # 打最新 latest
./repack-dsh-linux-cross.sh alpha           # 打最新 alpha
./repack-dsh-linux-cross.sh 0.2.0-rc.2      # 打指定版本
./repack-dsh-linux-cross.sh --slim alpha    # 摘掉 libreoffice 大包
./repack-dsh-linux-cross.sh --official      # 官方 registry（默认淘宝源）
./repack-dsh-linux-cross.sh --check         # 只查版本，不打包
```

产物与 Linux 原版**同名同格式**：`dsh-offline-<版本>[-slim]-linux-x64.tar.gz`，离线机上用法不变
（解压 → `sudo ./install.sh` → `dsh web --no-open`）。在真 Linux 机器上执行本脚本时，
会自动透传给原版 `repack-dsh.sh`，保留完整的运行校验。

### 9.3 与 Linux 原版的差异（注意）

| 项 | 说明 |
|---|---|
| 运行校验 | Windows 无法执行 linux 二进制，原版 `dsh --version` 运行校验替换为结构校验：`.node` 数量、关键 linux 原生模块齐全、无绝对路径软链、无断链、入口文件存在。**首次部署前建议在任一 linux 机器上解压跑一遍 `install.sh` + `dsh --version`** |
| install 脚本 | 必须加 `--ignore-scripts`：install 脚本若在 win 上跑会按 win32 平台装错；所有原生模块的预编译件都随包发布，跳过脚本无影响（与 npm 12 默认行为一致） |
| install.sh 执行位 | Windows 下 chmod 不生效，脚本用 `fix-tar-mode.mjs` 直接修补 tar 头 mode=0755，保证离线机上 `sudo ./install.sh` 可用 |
| npm 版本 | 需要支持 `--os/--cpu/--libc` 的 npm（Node 24 自带 npm 11.6 即可，实测 npm 12 亦可用）；脚本启动时会自检，不满足直接报错 |
| `--slim` | 摘除 `libreoffice-kit-wasm`（Linux 线用的是 wasm 版原生包）；该版本没有 linux 原生变体 |
