#!/usr/bin/env bash
#
# ai 子命令 —— 给 AI agent 的机器接口。动作：guide（默认）| commands | recipes

cmd_ai() {
  local __action=""
  cli_opt_init
  cli_opts "$@" || return $?
  __action=${SK_OPTS_LEFT[0]:-guide}
  case "$__action" in
    guide) ai_guide || return $? ;;
    commands) ai_commands || return $? ;;
    recipes) ai_recipes || return $? ;;
    *)
      redis_suggest_action "$__action" guide commands recipes
      return "$SK_USAGE"
      ;;
  esac
  return 0
}

ai_guide() {
  cat <<'EOF'
# RedisToolbox AI 使用指南

- 机器可读命令清单: redistoolbox ai commands
- 任务配方: redistoolbox ai recipes
- 完整离线参考: redistoolbox llms
- 优先只读命令；变更类命令必须显式 --apply/--yes 并经过确认。
- stdout 只输出数据；日志与进度在 stderr。
- --json 输出为单行合法 JSON；巡检命令退出码 1 表示有 FAIL 项。
- 退出码: 0 成功 / 1 一般错误或巡检 FAIL / 2 用法错 / 3 前置不满足 / 4 网络失败 / 5 校验失败。
EOF
  return 0
}

ai_commands() {
  local __i=0 __total=0
  __total=${#RDTB_REG_NAME[@]}
  printf '# name\tgroup\trisk\trequires\tusage\tdesc\n'
  while [ "$__i" -lt "$__total" ]; do
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
      "${RDTB_REG_NAME[$__i]}" "${RDTB_REG_GROUP[$__i]}" \
      "${RDTB_REG_RISK[$__i]}" "${RDTB_REG_REQUIRES[$__i]}" \
      "${RDTB_REG_USAGE[$__i]}" "${RDTB_REG_DESC[$__i]}"
    __i=$((__i + 1))
  done
  return 0
}

ai_recipes() {
  cat <<'EOF'
# task	command	note
一屏概况	redistoolbox info	只读；输出当前实例与客户端信息
健康巡检	redistoolbox health all --json	退出码 1=有 FAIL 项；stdout 单行 JSON
注册实例	redistoolbox instance add prod-redis --host 10.0.0.21 --port 6379	文件写入 ~/.redistoolbox/instances
连通性探测	redistoolbox ping -i prod-redis	缺少客户端或实例返回 3
实例校验	redistoolbox instance validate prod-redis	检查必填字段与端口
离线速查	redistoolbox cheat show keys	禁止普通巡检使用 KEYS *
Redis 概况	redistoolbox redis info -i prod-redis	支持 --json；分区 server/memory/replication 等
内存容量	redistoolbox redis memory -i prod-redis --json	used_memory / maxmemory / 碎片率
主从状态	redistoolbox redis replication -i prod-redis	role / master_link_status / slaveN
慢命令	redistoolbox redis slowlog -i prod-redis --limit 10	默认隐藏命令参数
哨兵主节点	redistoolbox redis sentinel master-addr mymaster -i sentinel	SENTINEL get-master-addr-by-name
集群状态	redistoolbox redis cluster info -i cluster	支持 --json
配置审计	redistoolbox redis audit -i prod-redis --json	只读，字段脱敏
大 Key 采样	redistoolbox redis bigkeys --match 'user:*' --limit 500 --top 10	SCAN 限量采样
RDB 备份	redistoolbox backup create -i prod-redis --tag daily	生成 manifest 与 sha256
恢复演练	redistoolbox restore <file.rdb>	默认演练；--apply --dest DIR --yes 才复制
EOF
  return 0
}

rdtb_cmd ai "AI 机器接口（guide/commands/recipes）" "ai [guide|commands|recipes]" \
  --group "扩展与基础" --risk low
