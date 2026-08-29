# 架构与数据模型

## 1. 分层结构

```mermaid
flowchart TB
    UI[ArkUI Pages<br/>页面与交互状态]
    SVC[Service<br/>业务校验、事务编排、角色规则]
    ALG[ScheduleAlgorithm<br/>纯函数排程与晋级]
    DAO[DAO<br/>表级读写]
    RDB[(ArkData RDB<br/>CampusSports.db)]
    PREF[(Preferences<br/>登录态与主题)]

    UI --> SVC
    SVC --> ALG
    SVC --> DAO
    DAO --> RDB
    SVC --> PREF
```

页面不直接拼接 SQL。Service 负责业务规则和跨 DAO 流程，DAO 负责单表或明确联表查询，`DBHelper` 负责建库、迁移和事务包装。`ScheduleAlgorithm` 不依赖页面或数据库，便于本地单元测试。

## 2. 12 张业务表

| 表 | 主要职责 |
| --- | --- |
| `user` | 账号、加盐哈希密码、角色、学校/学院/班级、启用状态 |
| `event` | 赛事基本信息、报名范围、时间、状态和创建人 |
| `event_item` | 赛事下的个人/团队项目、容量与队伍人数限制 |
| `team` | 项目内团队和队长 |
| `team_member` | 团队成员关系 |
| `registration` | 用户对项目的报名、所属队伍、审核状态和驳回原因 |
| `venue` | 场地名称和位置 |
| `event_time_slot` | 赛事可用日期、起止时间与场地 |
| `schedule` | 项目级轮次、对阵、场地、时间和比赛状态 |
| `match_result` | 赛程对应比分、胜者和录入时间 |
| `event_announcement` | 赛事公告和置顶状态 |
| `operation_log` | 关键管理操作审计记录 |

数据库采用逻辑关联字段维护业务关系，当前建表 SQL **没有声明数据库级外键约束**。一致性主要由 Service 校验、DAO 查询范围、唯一约束和事务保证，不能把逻辑关系表述成已经启用的真实外键。

```mermaid
erDiagram
    USER ||--o{ REGISTRATION : submits
    USER ||--o{ TEAM : captains
    USER ||--o{ TEAM_MEMBER : joins
    USER ||--o{ OPERATION_LOG : operates
    EVENT ||--o{ EVENT_ITEM : contains
    EVENT ||--o{ EVENT_TIME_SLOT : provides
    EVENT ||--o{ SCHEDULE : owns
    EVENT ||--o{ EVENT_ANNOUNCEMENT : publishes
    EVENT_ITEM ||--o{ TEAM : groups
    EVENT_ITEM ||--o{ REGISTRATION : receives
    EVENT_ITEM ||--o{ SCHEDULE : schedules
    TEAM ||--o{ TEAM_MEMBER : contains
    TEAM ||--o{ REGISTRATION : relates
    VENUE ||--o{ EVENT_TIME_SLOT : binds
    VENUE ||--o{ SCHEDULE : hosts
    SCHEDULE ||--o| MATCH_RESULT : records
```

## 3. 报名与审核一致性

- 个人报名和团队报名都以 `event_item` 为业务边界。
- `pending` 和 `approved` 计入有效报名/队伍容量，`rejected` 不占有效名额。
- 驳回后再次报名复用原报名记录，恢复为 `pending` 并清空旧驳回原因。
- 团队创建、加入和换队由事务包裹，避免队伍、成员与报名记录出现部分写入。
- 赛事进入 `ongoing` 或 `finished` 后，Service 层冻结单条和批量审核；批量操作先全量预检，避免部分成功。

## 4. 项目级单淘汰排程

### 4.1 对阵生成

对于 `n > 1` 支队伍：

```text
roundCount = ceil(log2(n))
totalSlots = 2 ^ roundCount
byeCount   = totalSlots - n
matchCount = n - 1
```

算法为前 `byeCount` 支输入队伍分配首轮轮空，其余队伍两两组成首轮比赛；后续轮次先建立空对阵位，等待比分录入后填入胜者。

12 支队伍的结果为：

```text
16 个完整签位
4 个首轮轮空
4 轮
11 场比赛
```

轮空按输入顺序确定，因此结果可复现，但不代表基于种子排名或历史实力实现了竞技公平的最优分配。

### 4.2 时间与场地分配

可用时间段按“日期 + 开始时间”升序划分为时间窗口。第 1 轮使用最早窗口，后续轮次依次使用后续窗口；轮内按可用“场地 + 时间段”进行贪心分配。

冲突检测规则：

- 同一日期、同一场地、时间区间重叠：场地冲突；
- 同一日期、同一队伍、时间区间重叠：队伍冲突；
- 时间段不足或发现冲突时，不保存不完整排程。

冲突检测对已排期场次进行两两比较，时间复杂度为 `O(m²)`，其中 `m` 为比赛数。毕业设计规模下可接受，但不适合直接推断为大规模调度平台的性能方案。

### 4.3 比分与晋级

`match_result` 与 `schedule` 分表保存。每轮全部有效结果录入后，算法校验比分、胜者归属和晋级人数，再按当前轮对阵顺序填入下一轮。赛事下的多个团队项目以 `eventItemId` 独立查询、生成、录分和排名，避免项目串项。

### 4.4 重新排程事务

项目重新排程前先完成全部业务校验和算法生成，确认能够形成完整无冲突赛程后，才进入数据库事务：

```mermaid
flowchart LR
    A[读取当前项目旧赛程] --> B[beginTransaction]
    B --> C[删除旧赛程对应比分]
    C --> D[按 eventItemId 删除旧赛程]
    D --> E[插入当前项目全部新赛程]
    E --> F[commit]
    C -.异常.-> R[rollBack]
    D -.异常.-> R
    E -.异常.-> R
```

另一个项目不进入删除范围。事务保证数据库写入失败时回滚，但不能把代码级事务保证扩大描述为所有异常场景都已完成设备注入测试。

## 5. HarmonyOS 多形态适配

`BreakpointSystem` 统一输出 `xs / sm / md / lg`，并监听：

- ArkUI `mediaquery`；
- 主窗口 `windowSizeChange`；
- `foldStatusChange`；
- `foldDisplayModeChange`。

宽屏判定为逻辑宽度至少 `840vp`，或设备报告折叠屏展开态；折叠状态不可用时，使用明显大屏物理宽度作为兜底。页面通过同一判断在底部 Tab、侧栏、单列、双列和 SplitView 之间切换，避免每个页面自行定义不一致断点。

## 6. 备份、恢复与导出

- `BackupService` 关闭 RDB 连接后复制整库文件到应用文档目录，恢复时先关闭连接、替换数据库文件，再重新初始化。
- `ExportService` 对已结束赛事按项目输出 CSV 分段，包含项目排名和本项目比赛记录。
- 这些能力依赖应用本地沙箱；没有云端备份、跨设备同步或服务端恢复中心。
