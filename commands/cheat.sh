#!/usr/bin/env bash
#
# cheat 子命令：离线命令速查。动作：list（默认）| show TOPIC

cmd_cheat() {
  local __action=""
  cli_opt_init
  cli_opts "$@" || return $?
  __action=${SK_OPTS_LEFT[0]:-list}
  case "$__action" in
    list) cheat_list ;;
    show)
      if [ -z "${SK_OPTS_LEFT[1]:-}" ]; then
        log_error "用法: redistoolbox cheat show <topic>"
        return "$SK_USAGE"
      fi
      cheat_show "${SK_OPTS_LEFT[1]}"
      ;;
    *)
      redis_suggest_action "$__action" list show
      return "$SK_USAGE"
      ;;
  esac
  return $?
}

cheat_list() {
  cat <<'EOF'
info       实例信息
memory     内存分析
keys       安全扫描（禁用 KEYS *）
persistence 持久化
replication 复制与集群
EOF
  return 0
}

cheat_show() {
  local __topic=${1:-}
  case "$__topic" in
    info)
      cat <<'EOF'
redis-cli INFO server
redis-cli INFO memory
redis-cli INFO replication
redis-cli INFO persistence
EOF
      ;;
    memory)
      cat <<'EOF'
redis-cli INFO memory
redis-cli MEMORY STATS
EOF
      ;;
    keys)
      cat <<'EOF'
redis-cli --scan --pattern 'session:*' --count 100
redis-cli TTL key
redis-cli TYPE key
EOF
      ;;
    persistence)
      cat <<'EOF'
redis-cli CONFIG GET save
redis-cli CONFIG GET appendonly
redis-cli LASTSAVE
EOF
      ;;
    replication)
      cat <<'EOF'
redis-cli INFO replication
redis-cli CLUSTER INFO
redis-cli CLUSTER NODES
redis-cli -p 26379 SENTINEL masters
EOF
      ;;
    *)
      redis_suggest_action "$__topic" info memory keys persistence replication
      return "$SK_USAGE"
      ;;
  esac
  return 0
}

rdtb_cmd cheat "离线命令速查" "cheat [list|show TOPIC]" \
  --group "收集与工具" --risk low
