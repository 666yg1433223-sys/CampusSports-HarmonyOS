# CampusSports

基于 HarmonyOS、ArkTS、ArkUI 与 ArkData RDB 实现的校园体育赛事管理应用。本项目面向本科毕业设计场景，覆盖赛事发布、个人与团队报名、审核、单淘汰赛程生成、比分推进、项目排名、统计、备份恢复和 CSV 导出，并对手机与折叠屏展开态进行了响应式适配。

> 本仓库是脱离论文、过程材料、数据库备份和设备数据的公开展示版。源代码对应最终冻结基线 `69d9e7f2ad57e2fe39a61b18dcaf0a65a08d8bee`。

## 项目亮点

- **完整业务闭环**：学生报名，管理员审核和编排，教师/管理员录分，系统推进晋级并生成项目排名。
- **赛事与项目分层**：一个赛事可包含多个个人或团队项目；赛程、比分和排名均以 `eventItemId` 隔离。
- **单淘汰自动排程**：支持非 2 的幂队伍数、轮空、轮次生成、场地与时间窗口分配以及冲突检测。
- **事务与一致性保护**：项目重新排程时，在一个真实 RDB 事务内完成旧比分删除、旧赛程替换和新赛程写入。
- **多形态 ArkUI**：统一断点系统监听窗口宽度和折叠状态，在窄屏底部 Tab 与展开态侧栏/分栏之间切换。
- **12 张业务表**：用户、赛事、项目、团队、成员、报名、场地、时间段、赛程、比分、公告和操作日志。
- **可恢复演示数据**：应用内整库备份/恢复、测试数据工厂、多项目成绩 CSV 导出。

## 界面预览

以下均为 Mate X7 模拟器上的真实工程画面，未使用设计稿冒充已实现页面。

| 登录页 | 最终窄屏导航与赛事页 |
| --- | --- |
| <img src="docs/images/login-expanded-light.jpg" alt="登录页" width="440"> | <img src="docs/images/events-folded-final.png" alt="最终窄屏赛事页" width="300"> |

| 展开态项目级赛程 |
| --- |
| <img src="docs/images/schedule-expanded-final-dark.png" alt="展开态项目级赛程" width="720"> |

| 多项目结果 | 管理员项目级编排 |
| --- | --- |
| <img src="docs/images/results-expanded-dark.jpg" alt="多项目结果" width="440"> | <img src="docs/images/admin-schedule-expanded.png" alt="管理员赛程编排" width="440"> |

| 数据统计 |
| --- |
| <img src="docs/images/stats-expanded.png" alt="数据统计" width="440"> |

更多画面见 [docs/images](docs/images)。

## 技术栈

| 范围 | 实现 |
| --- | --- |
| 平台 | HarmonyOS / OpenHarmony API 6.1.1(24) |
| 语言与界面 | ArkTS、ArkUI |
| 本地数据 | ArkData `relationalStore.RdbStore` |
| 应用结构 | Page → Service → DAO → RDB |
| 状态与偏好 | ArkData Preferences |
| 测试 | Hypium 本地单元测试 |
| 构建 | DevEco Studio / Hvigor |

## 核心业务

### 角色与能力

- **学生**：查看赛事和赛程、个人/团队报名、查看本人报名和本人赛程。
- **教师**：查看受限管理页面、名单、统计和比赛结果；可开始已截止赛事并录入/修改比分。
- **管理员**：赛事、项目、场地、时间段、审核、名单、赛程、公告、账号、日志、备份和导出管理。

这里的权限属于**本地应用层角色分流**，并非服务端鉴权或生产级 RBAC。

### 单淘汰排程

设参赛队伍数为 `n`：

- 比赛总数为 `n - 1`；
- 轮次为 `ceil(log2(n))`；
- 首轮轮空数为 `2^ceil(log2(n)) - n`。

例如 12 支队伍需要 4 轮、11 场比赛和 4 个首轮轮空名额。算法先按输入顺序构建完整对阵树，再把可用时间段按日期和开始时间组成时间窗口，按轮次进行确定性贪心分配。它保证已校验约束下的可复现排程，但**不宣称得到全局最优解**。

详细实现说明见 [架构与数据模型](docs/ARCHITECTURE.md)。

## 工程结构

```text
CampusSports-HarmonyOS/
├─ AppScope/                         # 应用级资源与配置
├─ entry/src/main/ets/
│  ├─ pages/                        # 24 个 ArkUI 页面
│  ├─ service/                      # 业务服务与纯排程算法
│  ├─ data/                         # DBHelper、SeedData 与 DAO
│  ├─ model/                        # 业务模型
│  └─ common/                       # 主题、响应式和通用工具
├─ entry/src/test/                  # 本地单元测试
├─ entry/src/ohosTest/              # 设备测试入口（不计入 40 条本地测试）
└─ docs/                            # 架构、测试、边界与真实截图
```

## 构建与运行

### 环境

- DevEco Studio 6.1.1 系列或可兼容版本；
- HarmonyOS / OpenHarmony SDK API 6.1.1(24)；
- 与 DevEco Studio 配套的 Node.js、JDK 和 Hvigor 工具链。

### 步骤

1. 使用 DevEco Studio 打开仓库根目录。
2. 等待工程同步并确认本机 SDK 配置可用。
3. 选择 `entry` 模块，通过 DevEco Studio 构建 HAP。
4. 连接模拟器或调试设备，安装并启动 `EntryAbility`。

若使用 DevEco Studio 自带 Hvigor 命令行，工程验收时采用的目标为：

```text
assembleHap --no-daemon
test --no-daemon
```

仓库不包含个人电脑的 `local.properties`、SDK 路径、签名配置、构建产物、设备数据库或 HAP 二进制文件。

## 测试证据

最终本地测试结果：

```text
ScheduleAlgorithm: 33
LocalUnit:           7
Total:              40
Failure:             0
Error:               0
Pass:               40
```

原始结果文本保存在 [docs/evidence/test_result.txt](docs/evidence/test_result.txt)。这 40 条是算法与局部工具的**本地单元测试**，不代表所有页面、数据库和设备流程都由自动化覆盖。设备端业务闭环主要依靠手工回归与截图证据验证。详细边界见 [测试说明](docs/TESTING.md)。

## 设计边界

本项目是可运行的本科毕业设计原型，不是生产级赛事平台：

- 数据和登录态位于本地设备，没有独立后端、云同步或多设备并发控制；
- 角色权限没有服务端安全边界；
- 默认演示账号与快捷登录仅用于本地教学/答辩演示；
- 密码处理不应直接作为生产系统安全方案；
- 排程使用确定性贪心策略，不保证全局最优或竞争性公平排序；
- 提供的验收 HAP 是 unsigned 调试/答辩包，不是应用市场发布包。

完整说明见 [安全与已知限制](docs/SECURITY_AND_LIMITS.md)。

## 开发与 AI 使用说明

项目开发过程中使用了 AI 辅助进行需求拆分、代码生成、审查、测试材料整理和 UI 迭代；项目范围选择、工程集成、真实设备操作、问题复核、证据边界和最终验收由项目执行过程确认。公开说明以真实代码和可追溯测试结果为准，不把未验证能力写成已实现结果。

## 许可

本仓库暂未声明开源许可证，仅用于个人作品集展示和技术交流。未经许可，不代表允许复制后作为课程设计、毕业设计或商业项目提交。
