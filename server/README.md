# CampusSports 本机共享服务

这个目录提供 Node.js + MySQL 服务，供鸿蒙应用的“联网共享”模式使用。默认 API 地址为 `http://127.0.0.1:8787`，数据库为 `127.0.0.1:3307/campus_sports`。后端固定监听电脑的回环地址，通过 HDC 反向端口映射供连接到电脑的设备或模拟器访问。

“本机演示”使用设备内的 RDB 和 Preferences，不需要启动这里的服务。两种模式的数据分别保存，切换后需要重新登录；连接失败不会自动切回本机数据。

## 运行前准备

- 保留完整工程：后端会读取相邻的 `entry/src/main/ets/`，在 Node 中复用模型、DAO 和业务服务，只复制 `server/` 无法运行。
- 准备 Node.js 和 npm，并确保 `node`、`npm` 可在终端调用。本次依赖安装和部分测试使用 Node.js `24.14.1`；仓库没有声明最低 Node 版本。
- 准备独立的 MySQL 8 实例。现有配置和建表语句使用 MySQL 8 的排序规则、表达式默认值，不以 MariaDB 或旧版 MySQL 为兼容目标。
- 如需连接鸿蒙应用，准备 DevEco Studio SDK 中的 HDC，并先启动模拟器或连接设备。

以下命令除特别注明外，都在工程的 `server/` 目录执行：

```sh
npm ci
```

`npm ci` 按 `package-lock.json` 安装依赖。数据库文件、运行日志、凭据、设备导出文件应保存在被 Git 忽略的 `server/.local/`，不要上传到仓库。

## Windows：使用已有脚本

工程根目录提供快捷启动和停止入口：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\启动本机服务.ps1 -OpenApp
powershell -NoProfile -ExecutionPolicy Bypass -File .\停止本机服务.ps1
```

启动顺序为项目独立 MySQL → Node 后端 → HDC 反向映射。`-OpenApp` 会打开已安装的 `com.campus.sports` 应用；不传该参数只启动服务并连接设备。默认设备为 `127.0.0.1:5555`，脚本不会替你启动模拟器。若先启动服务后打开模拟器，再运行启动脚本可补建映射。

**这些脚本保留了原 Windows 环境的路径默认值，新电脑不能直接假定可用：**

- `runtime/start-mysql.ps1` 支持 `-MySqlHome` 和 `-Port`，MySQL 安装目录必须包含 `bin/mysql.exe` 和 `bin/mysqld.exe`。
- `runtime/start-local.ps1` 支持 `-NodePath`、`-HdcPath`、`-Device`、API `-Port` 和 `-OpenApp`。它依赖 Windows 的进程与网络管理命令，不能直接用于 macOS/Linux。
- `start-local.ps1` 内部调用 `start-mysql.ps1` 时没有传递 MySQL 安装目录，仍使用脚本中的默认路径。先手动传一次 `-MySqlHome` 并不会让总启动脚本记住新路径。安装目录不一致时，可按下面的手动入口运行。

在 `server/` 目录用实际安装目录启动项目 MySQL：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\runtime\start-mysql.ps1 -MySqlHome "C:\path\to\mysql"
```

脚本会在 `.local/mysql/` 创建独立数据目录，在 `.local/mysql-credentials.json` 保存随机生成的应用和管理凭据，并创建 `campus_sports` 数据库及 `campus_app` 用户。它不负责创建演示账号。随后按下文执行建表、初始化账号和 `npm start`，再手动建立 HDC 映射即可。

通过总启动脚本运行的后端，会记录进程身份供停止脚本核验。`npm start` 手动启动的后端应在对应终端按 `Ctrl+C` 停止。项目 MySQL 可单独停止：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\runtime\stop-mysql.ps1
```

停止脚本会核验数据库数据目录；不会关闭模拟器。`runtime/start-docker.ps1` 只是原 Windows 环境的 Docker Desktop 辅助脚本，不会创建本项目的数据库或容器，当前启动流程不依赖它。

## macOS/Linux：手动配置独立 MySQL

仓库没有 macOS/Linux 的一键启动脚本。以下说明根据当前入口和配置格式整理，**本次尚未在 macOS 上运行 MySQL、启动后端或验证设备联网**。

先使用本机 MySQL 的管理方式准备一个独立实例，配置为只监听 `127.0.0.1:3307`，使用单独的数据目录，不复用其他项目的数据目录或已有 MySQL 服务端口。若使用 MySQL 自带命令手动初始化，可参考以下配置；请把路径换成本机 `server/` 的绝对路径：

```ini
# 保存为 server/.local/mysql/my.cnf
[mysqld]
datadir=/absolute/path/to/CampusSports/server/.local/mysql/data
port=3307
bind-address=127.0.0.1
mysqlx=0
character-set-server=utf8mb4
collation-server=utf8mb4_0900_ai_ci
log-error=/absolute/path/to/CampusSports/server/.local/mysql/mysql-error.log
```

在 `server/` 目录创建配置目录后保存上述文件。只有首次创建、且数据目录为空时才执行 `--initialize`；已有实例不要重新初始化。以下命令要求 `mysqld` 已在 PATH 中，并以可写该数据目录的普通系统用户运行：

```sh
mkdir -p .local/mysql/data
mysqld --defaults-file="$PWD/.local/mysql/my.cnf" --initialize
mysqld --defaults-file="$PWD/.local/mysql/my.cnf"
```

第二条 `mysqld` 命令保持前台运行。在另一个终端中，按本机 MySQL 初始化提示获取临时 root 密码并完成 root 密码设置，再连接这个 `3307` 实例创建应用数据库和账号。示例 SQL 中的占位口令必须替换为你自己的数据库口令：

```sql
CREATE DATABASE campus_sports
  CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER 'campus_app'@'127.0.0.1' IDENTIFIED BY 'REPLACE_WITH_YOUR_DATABASE_PASSWORD';
GRANT ALL PRIVILEGES ON campus_sports.* TO 'campus_app'@'127.0.0.1';
```

在 `server/.local/mysql-credentials.json` 中保存应用连接参数；这里使用 `campus_app` 的口令，不需要保存 root 口令：

```json
{
  "host": "127.0.0.1",
  "port": 3307,
  "database": "campus_sports",
  "user": "campus_app",
  "password": "REPLACE_WITH_YOUR_DATABASE_PASSWORD"
}
```

后端默认读取这个文件。也可使用环境变量 `CAMPUS_MYSQL_CREDENTIALS` 指向你自己的配置文件，建议使用绝对路径：

```sh
export CAMPUS_MYSQL_CREDENTIALS="$PWD/.local/mysql-credentials.json"
chmod 600 "$CAMPUS_MYSQL_CREDENTIALS"
```

Windows PowerShell 对应写法为：

```powershell
$env:CAMPUS_MYSQL_CREDENTIALS = (Resolve-Path .\.local\mysql-credentials.json).Path
```

环境变量只在当前终端及其子进程中生效；换终端运行建表、测试或后端时需要重新设置。自定义数据库端口时，凭据文件的 `port` 必须与实例一致。API 端口是独立的 `CAMPUS_API_PORT`，默认 `8787`；应用不需要填写数据库口令。

## 建表、初始化账号与启动

数据库及应用账号准备好后，在 `server/` 目录运行：

```sh
npm run schema
```

看到 `Schema ready` 表示建表入口执行完成。它根据客户端 `DBHelper.ets` 的建表定义生成 MySQL 表，并补充会话、关注和浏览统计表。**建表和后端启动均不会自动创建演示账号或赛事，也不会自动补迁已有表的字段。** 从旧版本升级数据库时，应先备份并核对表结构；重复执行 `npm run schema` 只会确保表存在。

新空库可以用 MySQL 客户端连接应用数据库：

```sh
mysql --protocol=TCP -h 127.0.0.1 -P 3307 -u campus_app -p campus_sports
```

首次本地演示可执行以下 SQL，创建与应用快捷登录对应的三个账号。密码哈希与当前 `src/loader.cjs` 的实现一致，演示登录密码均为 `123456`：

```sql
INSERT INTO `user` (`account`, `password`, `name`, `role`) VALUES
  ('admin', SHA2(CONCAT('CampusSports@2026', '123456'), 256), '演示管理员', 'admin'),
  ('T20230001', SHA2(CONCAT('CampusSports@2026', '123456'), 256), '演示教师', 'teacher'),
  ('20230001', SHA2(CONCAT('CampusSports@2026', '123456'), 256), '演示学生', 'student');
```

已有同名账号时不要重复插入，也不要覆盖原有密码。上述账号仅用于本机演示；它们不会生成截图中的赛事数据。联网模式下的快捷登录只登录已有账号，不会自动补建教师。需要保留设备里的完整演示数据时，使用下一节的空库导入方式，并跳过这里的账号插入。

启动后端：

```sh
npm start
```

启动时会再次检查表是否存在，正常后输出 `CampusSports API listening on 127.0.0.1:8787`。另开终端检查：

```sh
curl http://127.0.0.1:8787/api/health
```

预期响应为 `{"data":{"status":"ok","database":"mysql"}}`，该检查实际访问 MySQL。修改被后端复用的 `.ets` 业务文件后，需要重启 Node 清除模块缓存。

## 可选：导入设备的已有演示数据

`scripts/export-device-data.py` 读取已停止应用后取得的完整数据副本，要求来源目录中包含 `rdb/CampusSports.db`，以及需要迁移的 `preferences/` 文件。单独一个应用内导出的数据库备份不包含全部 Preferences 数据。设备取数过程没有封装成通用脚本，需自行取得一致、完整的副本。

例如，在 `server/` 下把副本放到 `.local/import/device/` 后：

```sh
python3 scripts/export-device-data.py .local/import/device .local/import/device-data.json
npm run schema
node scripts/import-device-data.cjs .local/import/device-data.json
```

导出器会写 JSON，并在来源目录生成 `CampusSports-before-online.sqlite` 一致性备份。导入器要求所有目标业务表为空，按事务写入用户、赛事、报名、赛程、成绩、公告、关注与浏览统计等数据；目标表非空时拒绝覆盖。相同 JSON 的重复导入通过指纹识别后跳过。导入文件包含账号哈希和业务记录，只保存在本地。

## 连接鸿蒙应用

以下命令与 `runtime/start-local.ps1` 使用的命令一致。先让 HDC 可在 PATH 中调用；将 `<device-id>` 替换为第一条命令显示的设备标识：

```sh
hdc list targets
hdc -t <device-id> rport tcp:8787 tcp:8787
hdc -t <device-id> fport ls
```

映射列表应出现对应设备的 `tcp:8787 tcp:8787 [Reverse]`。如果已有这条映射，可直接使用。API 端口有变化时，映射两端端口和应用地址也要同步修改。设备重启或重新连接后需重新检查映射。

应用“数据连接”页选择“联网共享”，服务器地址填 `http://127.0.0.1:8787`，点击“测试连接”，再“保存并重新登录”。这里的回环地址通过 HDC 映射访问电脑；仅填写电脑局域网 IP 无法访问当前固定监听回环地址的后端。

如需从终端打开已经安装的应用：

```sh
hdc -t <device-id> shell aa start -a EntryAbility -b com.campus.sports
```

## 测试与排查

不需要数据库的三项检查可单独运行：

```sh
node --test --test-name-pattern="every public RPC|roles and current-user|response sanitation" tests/backend.test.cjs
```

| 检查 | 运行条件与范围 |
| --- | --- |
| 上述三项检查 | 不启动服务器、不连接数据库；覆盖 RPC 白名单与服务加载、角色及当前用户校验、返回值密码脱敏。 |
| `npm test` | 需要可连接的独立 MySQL、正确的凭据文件和已初始化表结构；统计集成测试还需要至少一个启用的学生和管理员账号。业务链与统计用例在事务中创建数据后回滚。 |
| `backend.test.cjs` 中的 HTTP 用例 | 需要数据库，因为请求在检查会话前先进入数据库事务；用例自己监听临时 HTTP 端口，无需先运行 `npm start`。 |
| `node scripts/check-two-sessions.cjs` | 需要已启动的 `127.0.0.1:8787` 后端，以及特定的已导入演示数据：`admin`、`20230001` 仍使用演示密码，至少 32 场赛事，包含“南宁高校三人篮球交流赛”及其赛程和热度基线。它会切换关注状态后恢复，并注销测试会话，不适用于刚建好的空库。 |

本次公开仓库整理已完成 `npm ci` 和上述三项不依赖数据库的检查。MySQL 集成测试、完整 `npm test`、两会话联调、macOS 手动部署及 HDC 联网未在本次重新验证，不能把前三项通过当作全链路验收。

常见问题：

- `ENOENT` 或无法读取配置：检查凭据文件是否存在，以及当前终端的 `CAMPUS_MYSQL_CREDENTIALS` 是否指向正确文件。
- 数据库连接被拒绝：先确认独立 MySQL 已启动，实际监听端口与 JSON 中的 `host`、`port` 一致；不要为了启动本项目而停止其他项目的 MySQL。
- 健康检查正常但无法登录：检查共享库是否已初始化或导入账号、账号是否启用，以及是否仍使用演示密码。本机模式中的账号不会自动复制到 MySQL。
- 电脑健康检查成功但设备连接失败：检查 HDC 的设备标识及 `[Reverse]` 映射，再核对应用服务器地址。
- 修改 `.ets` 后行为没有变化：停止并重新启动 Node 后端。

Windows 脚本的后端日志位于 `.local/backend-stdout.log`、`.local/backend-stderr.log`；MySQL 错误日志位于 `.local/mysql/mysql-error.log`。手动 `npm start` 的日志直接显示在当前终端。当前服务用于本机演示和调试，没有提供公网部署、TLS 或生产级账号初始化方案。
