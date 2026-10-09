# 本地主机逻辑测试

本目录的 22 个 `*.test.cjs` 文件通过 Node.js 加载和转译工程中的 ArkTS 业务源码，验证业务规则、状态切换、数据库迁移与平台边界。

## 运行全部测试

在 CampusSports 工程根目录执行以下命令，适用于 macOS 和 Windows：

```sh
npm ci --prefix server
node tests/run-tests.cjs
```

`npm ci` 按现有 `server/package-lock.json` 安装依赖，不升级版本。测试优先复用其中锁定的 TypeScript 5.9.3。后端服务和 MySQL 无需启动。`run-tests.cjs` 自动枚举本目录的测试文件，不依赖 shell 对通配符的展开，任一测试失败时返回非零退出码。

需要支持 `node:test` 和 `node:sqlite`（`DatabaseSync`）的 Node.js；建议使用 Node 24。本次实际运行版本为 DevEco 随附的 Node v24.14.1。若命令行找不到 `node`，可以使用已安装的 Node 完整路径，例如本机 macOS：

```sh
"/Applications/DevEco-Studio.app/Contents/tools/node/bin/node" tests/run-tests.cjs
```

Windows PowerShell 使用完整可执行文件路径时，需要在路径前加 `&`。Node 版本过旧导致的 `node:sqlite` 模块缺失应通过更换测试用 Node 解决。

## 指定 TypeScript 路径

所有测试共用 `load-typescript.cjs`，按以下顺序查找编译器：

1. 命令行传入的路径，或环境变量 `CAMPUS_TYPESCRIPT_PATH`（命令行优先）。
2. `server/node_modules/typescript`。
3. Node 模块解析可找到的 `typescript`。
4. 当前 Node 可执行文件旁的 DevEco `tools/hvigor/hvigor/node_modules/typescript`，以及 macOS 默认 DevEco 安装目录。

显式路径可以指向 `typescript.js` 文件或 TypeScript 包目录；相对路径以执行命令时的工作目录为基准。显式路径错误会直接报错，不会悄悄切换编译器。统一入口会显示实际 Node 和 TypeScript 版本。DevEco 随附的 TypeScript 版本可能不同，本机为 4.9.5；需要复现本次结果时使用锁定的 5.9.3。

运行全部测试并显式指定编译器：

```sh
node tests/run-tests.cjs ./server/node_modules/typescript/lib/typescript.js
```

直接运行单个文件时，原有的路径参数仍然有效：

```sh
node tests/native-services.test.cjs ./server/node_modules/typescript/lib/typescript.js
```

也可以设置环境变量，例如 macOS/zsh：

```sh
CAMPUS_TYPESCRIPT_PATH="/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript/lib/typescript.js" node tests/run-tests.cjs
```

Windows PowerShell：

```powershell
$env:CAMPUS_TYPESCRIPT_PATH = 'C:\your-install\typescript\lib\typescript.js'
node tests/run-tests.cjs
Remove-Item Env:CAMPUS_TYPESCRIPT_PATH
```

## 测试范围与最近结果

2026-10-09 在 macOS 上使用 Node v24.14.1、TypeScript 5.9.3 运行 `node tests/run-tests.cjs`：22 个文件全部成功，Node 测试运行器报告 **131 项通过、0 项失败、0 项跳过**。

其中 4 个文件保留原有的自定义运行器，Node 将每个文件计为 1 项；它们内部另有 `native-demo` 4 项、`native-services` 43 项、`remote-gateway` 12 项、`widget-events` 12 项检查，全部通过。因此去除这 4 个文件级计数后，实际为 127 + 71 = **198 项命名检查**。Windows 的加载与执行路径已统一，但本轮没有在 Windows 主机实际复测。

- 覆盖真实源码的业务逻辑、权限及账户切换边界、赛事发现与关注、项目规格、演示数据编排、赛程展示状态和动效控制逻辑。
- 部分 DAO 与迁移测试使用 Node 内存 SQLite；平台 Preferences、通知、Live View、桌面卡片、网络等能力使用受控模拟。
- 不连接真实 MySQL，不访问 `server/.local`，不替代 `server/tests` 后端集成测试。
- TypeScript 转译不等于 ArkTS 完整类型检查；主机测试不证明 ArkUI 布局、系统通知权限、Live View、桌面卡片或真机生命周期表现。完整构建及模拟器/真机验证仍需分别执行。
- Node 可能提示 SQLite 为实验功能；该提示与测试失败是不同结果，应以测试退出码和失败统计为准。
