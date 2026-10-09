# 当前构建与测试记录

本次记录日期：2026-10-09。对象为本仓库从旧版展示工程同步后的当前主工程，不沿用 8 月冻结版本的测试结论。

| 检查 | 本次结果 | 范围 |
| --- | --- | --- |
| HarmonyOS HAP 完整构建 | 通过 | 在 macOS 上使用已安装 DevEco Studio 的 API 26 SDK，执行 `clean assembleHap --no-daemon`，ArkTS 重新编译并生成未签名 HAP |
| 本地逻辑与服务测试 | 22 个文件全部通过 | Node.js 24.14.1、锁定 TypeScript 5.9.3；页面策略、赛事发现、报名约束、赛程、动效状态、卡片、原生能力替身、远程网关和本机/联网边界 |
| 后端无数据库测试 | 3 项通过 | RPC 白名单与源代码签名、角色与当前用户身份校验、响应脱敏与 Map 序列化 |

本地测试中，Node runner 统计 131 个成功项，包括 127 个 `node:test` 用例及 4 个旧式脚本入口；这 4 个脚本另外报告 71 个内部命名检查。合计 198 个命名检查，全部通过，无失败或跳过。脚本入口不可与内部检查重复相加。

## 重现命令

从工程根目录执行：

```sh
npm --prefix server ci
node tests/run-tests.cjs

node --test --test-name-pattern '^(every public RPC|roles and current-user|response sanitation)' server/tests/backend.test.cjs
```

在已经配置 Node、Java 与 SDK 环境的 DevEco Hvigor 命令行中执行：

```text
hvigorw --mode module -p product=default -p module=entry@default clean assembleHap --no-daemon
```

`hvigorw` 为本机 DevEco 提供的工具。未签名产物位于 `entry/build/default/outputs/default/entry-default-unsigned.hap`。完整构建仍有既有的 API 弃用及异常处理提醒，本次没有扩大到业务或 UI 重构。

## 本轮没有验证的范围

本轮没有重新安装到模拟器或真机，也没有运行 Hypium 设备测试、系统权限或锁屏实况窗测试。README 展示的是既有开发截图。

本轮没有配置新的 MySQL 实例，因此没有运行真实 MySQL 集成用例、后端完整启动和模拟器联网联调。它们需要独立数据库与本机凭据，执行方法和条件见 [后端说明](../server/README.md)。

旧版的 40 项测试原始记录和旧截图位于 [历史归档](archive/README.md)。
