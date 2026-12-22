# RedisToolbox

[![OToolkit 官网](https://img.shields.io/badge/🌐-OToolkit%20官网-0d7a5f)](https://otoolkit.github.io/)

离线可用、可交互、可扩展的 Redis 运维工具箱，支持 Redis / Valkey / Sentinel / Cluster。

> 当前版本 **0.2.0（只读基础层）**：在 0.1.0 骨架上实现 `redis_exec`（连接/认证/超时）与 `redis info|memory|keyspace|replication|slowlog` 只读子命令。

> 统一官网：[https://otoolkit.github.io/#redis](https://otoolkit.github.io/#redis) · 所属组织：[OToolkit](https://github.com/otoolkit)

## 快速开始

    ./bin/redistoolbox --help
    ./bin/redistoolbox version
    ./bin/redistoolbox doctor
    ./bin/redistoolbox llms

    ./bin/redistoolbox instance add demo --host 127.0.0.1
    ./bin/redistoolbox instance use demo
    ./bin/redistoolbox instance validate demo
    ./bin/redistoolbox info
    ./bin/redistoolbox ping
    ./bin/redistoolbox redis info --json

## 命令

| 命令 | 说明 |
|---|---|
| `version` | 打印工具箱、API 与 ShellKit 版本 |
| `doctor` | 运行环境与工具链自检 |
| `llms` | 打印离线 AI 参考（docs/llms.txt） |
| `ai [guide\|commands\|recipes]` | AI Agent 机器接口 |
| `cheat [list\|show TOPIC]` | 离线命令速查 |
| `instance` | 实例配置管理（list/path/show/add/use/current/remove/validate） |
| `info [-i NAME]` | 工具箱与实例概况（只读） |
| `ping [-i NAME]` | 实例连通性/可用性探测 |
| `redis <info\|memory\|keyspace\|replication\|slowlog>` | Redis 只读查询（支持 `-i NAME`、`--json`、`--limit`、`--timeout`） |
| `health [scope] [--json]` | 基础健康巡检（退出码 1 表示有 FAIL） |
| `extend` | 扩展管理（list/path/new/doc） |
| `embed` | 嵌出基础库到其他工程（to DIR / api） |
| `api` | 打印公开 API |

## 实例配置

实例配置保存在 `~/.redistoolbox/instances/<name>.conf`，只使用 `KEY=VALUE`，不 `source`。
示例：

    RDTB_ENGINE=redis
    RDTB_ENV=production
    RDTB_HOST=10.10.10.21
    RDTB_PORT=6379
    RDTB_USER=monitor
    RDTB_DB=0
    RDTB_CREDENTIAL_FILE=/etc/redistoolbox/credentials/redis.pass
    RDTB_REDIS_MODE=standalone

配置文件只保存凭证文件引用，不在命令行传明文口令。

## Redis 只读查询（redis 子命令）

    redistoolbox redis info [section] [-i NAME] [--json] [--timeout SEC]
    redistoolbox redis memory [-i NAME] [--json]
    redistoolbox redis keyspace [-i NAME] [--json]
    redistoolbox redis replication [-i NAME] [--json]
    redistoolbox redis slowlog [--limit N] [-i NAME] [--json]

- 连接与认证来自实例 profile，密码通过凭证文件读取并以 `REDISCLI_AUTH` 注入子进程，不进入命令行参数与日志。
- 默认超时 5 秒，可通过 `--timeout` 或配置 `RDTB_TIMEOUT` 覆盖。
- `slowlog` 默认只显示 ID/时间/耗时/命令名，参数以 `<redacted>` 隐藏；`--limit` 范围 1..128，默认 10。
- `redis info` 默认输出原始 INFO；`--json` 输出按分区嵌套的单行 JSON。

## 工程结构

    bin/redistoolbox             入口
    lib/bootstrap.sh       基础层入口（embed / use_toolbox 引用这一层）
    lib/redis.sh        领域 API（redis_*）
    lib/registry.sh        命令元数据（rdtb_cmd）
    lib/app.sh             应用装配层
    lib/interactive.sh     交互菜单 + REPL
    commands/*.sh          子命令（文件末尾 rdtb_cmd 注册）
    ext/                   扩展
    docs/llms.txt          离线 AI 参考
    tests/                 测试
    vendor/shellkit/       ShellKit 1.15.0 副本

## 命名约定

- 仓库 / CLI: `redistoolbox`
- 产品名: `RedisToolbox`
- 工程变量前缀: `RDTB_*`；命令注册: `rdtb_cmd`；领域 API: `redis_*`
- 数据目录: `~/.redistoolbox/`；日志: `~/.local/share/redistoolbox/logs`

## 开发

    make test        # 全部测试
    make lint        # shellcheck（装了才跑）
    make fmt         # shfmt 只检查不改
    make version     # 打印版本
    make completion  # 输出 bash 补全脚本

贡献前请先读 `AGENTS.md`。
