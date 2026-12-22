#!/usr/bin/env bash
#
# redis 子命令：Redis 只读查询基础层。
# 动作：info | memory | keyspace | replication | slowlog

cmd_redis() {
  local __sub="" __rd_inst="" __rd_json=0 __rd_limit="" __rd_timeout="" __rd_help="" RDTB_EXEC_TIMEOUT=""
  cli_opt_init
  cli_opt __rd_inst --instance -i 1
  cli_opt __rd_json --json
  cli_opt __rd_limit --limit 1
  cli_opt __rd_timeout --timeout 1
  cli_opt __rd_help --help -h
  cli_opts "$@" || return $?
  if [ "$__rd_help" = "1" ]; then
    printf '%s\n' '用法: redistoolbox redis <info|memory|keyspace|replication|slowlog> [-i INSTANCE] [--json] [--limit N] [--timeout SEC]'
    return 0
  fi
  app_conf_load || return $?

  __sub=${SK_OPTS_LEFT[0]:-}
  if [ -z "$__sub" ]; then
    log_error "用法: redistoolbox redis <info|memory|keyspace|replication|slowlog> [-i INSTANCE] [--json]"
    return "$SK_USAGE"
  fi
  if [ -n "$__rd_timeout" ]; then
    case "$__rd_timeout" in
      '' | *[!0-9]*) log_error "--timeout 必须为正整数秒: $__rd_timeout"; return "$SK_USAGE" ;;
    esac
    if [ "$__rd_timeout" -le 0 ]; then
      log_error "--timeout 必须大于 0: $__rd_timeout"
      return "$SK_USAGE"
    fi
    RDTB_EXEC_TIMEOUT="$__rd_timeout"
  fi
  __rd_inst=$(redis_pick_instance "$__rd_inst") || return $?

  local __rst=0
  case "$__sub" in
    info) _rdtb_redis_info "$__rd_inst" "${SK_OPTS_LEFT[1]:-}" "$__rd_json" || __rst=$? ;;
    memory) _rdtb_redis_memory "$__rd_inst" "$__rd_json" || __rst=$? ;;
    keyspace) _rdtb_redis_keyspace "$__rd_inst" "$__rd_json" || __rst=$? ;;
    replication) _rdtb_redis_replication "$__rd_inst" "$__rd_json" || __rst=$? ;;
    slowlog) _rdtb_redis_slowlog "$__rd_inst" "$__rd_limit" "$__rd_json" || __rst=$? ;;
    *)
      redis_suggest_action "$__sub" info memory keyspace replication slowlog
      return "$SK_USAGE"
      ;;
  esac
  return "$__rst"
}

_rdtb_redis_info() {
  local __inst=${1:-} __section=${2:-} __json=${3:-0} __rawout=""
  case "$__section" in
    '' | all | default | everything | server | clients | memory | persistence | stats | replication | cpu | commandstats | latencystats | errorstats | cluster | keyspace | modules) ;;
    *)
      log_error "未知 INFO 分区: $__section（可用: all|default|server|clients|memory|persistence|stats|replication|cpu|commandstats|latencystats|errorstats|cluster|keyspace|modules）"
      return "$SK_USAGE"
      ;;
  esac
  if [ -n "$__section" ]; then
    __rawout=$(redis_exec "$__inst" INFO "$__section") || return $?
  else
    __rawout=$(redis_exec "$__inst" INFO) || return $?
  fi
  if [ -z "$__rawout" ]; then
    log_error "INFO 返回为空: $__inst"
    return "$SK_ERR"
  fi
  if [ "$__json" = "1" ]; then
    printf '%s\n' "$__rawout" | tr -d '\r' | redis_info_to_json
  else
    printf '%s\n' "$__rawout" | tr -d '\r'
  fi
  return 0
}

_rdtb_redis_memory() {
  local __inst=${1:-} __json=${2:-0} __raw="" __clean="" __line="" __k="" __v=""
  local __out="{" __first=1
  __raw=$(redis_exec "$__inst" INFO memory) || return $?
  __clean=$(printf '%s\n' "$__raw" | tr -d '\r' | awk '/^[A-Za-z0-9_]+:/ { print }')
  if [ -z "$__clean" ]; then
    log_error "INFO memory 返回为空或无法解析: $__inst"
    return "$SK_ERR"
  fi
  if [ "$__json" = "1" ]; then
    while IFS= read -r __line; do
      [ -n "$__line" ] || continue
      __k=${__line%%:*}
      __v=${__line#*:}
      if [ "$__first" = "1" ]; then __first=0; else __out="$__out,"; fi
      __out="$__out\"$(redis_json_escape "$__k")\":\"$(redis_json_escape "$__v")\""
    done <<EOF
$__clean
EOF
    __out="$__out}"
    printf '%s\n' "$__out"
  else
    while IFS= read -r __line; do
      [ -n "$__line" ] || continue
      __k=${__line%%:*}
      __v=${__line#*:}
      printf '%s: %s\n' "$__k" "$__v"
    done <<EOF
$__clean
EOF
  fi
  return 0
}

_rdtb_redis_keyspace() {
  local __inst=${1:-} __json=${2:-0} __raw="" __data="" __db="" __keys="" __expires="" __avg="" __first=1
  __raw=$(redis_exec "$__inst" INFO keyspace) || return $?
  __data=$(printf '%s\n' "$__raw" | tr -d '\r' | awk -F'[:=,]' '/^db[0-9]+:/ { printf "%s\t%s\t%s\t%s\n", $1, $3, $5, $7 }')
  if [ "$__json" = "1" ]; then
    printf '{"databases":['
    while IFS='	' read -r __db __keys __expires __avg; do
      [ -n "$__db" ] || continue
      redis_is_number "$__keys" || __keys=0
      redis_is_number "$__expires" || __expires=0
      redis_is_number "$__avg" || __avg=0
      if [ "$__first" = "1" ]; then __first=0; else printf ','; fi
      printf '{"db":"%s","keys":%s,"expires":%s,"avg_ttl":%s}' "$(redis_json_escape "$__db")" "$__keys" "$__expires" "$__avg"
    done <<EOF
$__data
EOF
    printf ']}\n'
  else
    printf '%-8s %-12s %-10s %s\n' DB KEYS EXPIRES AVG_TTL
    while IFS='	' read -r __db __keys __expires __avg; do
      [ -n "$__db" ] || continue
      printf '%-8s %-12s %-10s %s\n' "$__db" "$__keys" "$__expires" "$__avg"
    done <<EOF
$__data
EOF
  fi
  return 0
}

_rdtb_redis_replication() {
  local __inst=${1:-} __json=${2:-0} __raw="" __clean="" __line="" __k="" __v=""
  local __out="{" __first=1 __pair="" __rest="" __pk="" __pv="" __obj="" __firstkv=1
  __raw=$(redis_exec "$__inst" INFO replication) || return $?
  __clean=$(printf '%s\n' "$__raw" | tr -d '\r' | awk '!/^#/ && /:/ { print }')
  if [ -z "$__clean" ]; then
    log_error "INFO replication 返回为空或无法解析: $__inst"
    return "$SK_ERR"
  fi
  if [ "$__json" = "1" ]; then
    while IFS= read -r __line; do
      [ -n "$__line" ] || continue
      __k=${__line%%:*}
      __v=${__line#*:}
      if [ "$__first" = "1" ]; then __first=0; else __out="$__out,"; fi
      case "$__k" in
        slave[0-9]*)
          __obj="{"
          __firstkv=1
          __rest="$__v"
          while [ -n "$__rest" ]; do
            case "$__rest" in
              *,*) __pair=${__rest%%,*}; __rest=${__rest#*,} ;;
              *) __pair="$__rest"; __rest="" ;;
            esac
            __pk=${__pair%%=*}
            __pv=${__pair#*=}
            if [ "$__firstkv" = "1" ]; then __firstkv=0; else __obj="$__obj,"; fi
            __obj="$__obj\"$(redis_json_escape "$__pk")\":\"$(redis_json_escape "$__pv")\""
          done
          __obj="$__obj}"
          __out="$__out\"$(redis_json_escape "$__k")\":$__obj"
          ;;
        *)
          __out="$__out\"$(redis_json_escape "$__k")\":\"$(redis_json_escape "$__v")\""
          ;;
      esac
    done <<EOF
$__clean
EOF
    __out="$__out}"
    printf '%s\n' "$__out"
  else
    while IFS= read -r __line; do
      [ -n "$__line" ] || continue
      __k=${__line%%:*}
      __v=${__line#*:}
      printf '%s: %s\n' "$__k" "$__v"
    done <<EOF
$__clean
EOF
  fi
  return 0
}

_rdtb_redis_slowlog() {
  local __inst=${1:-} __limit=${2:-} __json=${3:-0} __len="" __raw="" __entries="" __id="" __ts="" __dur="" __cmd=""
  [ -n "$__limit" ] || __limit=10
  case "$__limit" in
    '' | *[!0-9]*) log_error "--limit 必须为正整数: $__limit"; return "$SK_USAGE" ;;
  esac
  if [ "$__limit" -lt 1 ] || [ "$__limit" -gt 128 ]; then
    log_error "--limit 必须在 1..128 之间: $__limit"
    return "$SK_USAGE"
  fi
  __len=$(redis_exec "$__inst" SLOWLOG LEN) || return $?
  __len=${__len%%$'\n'*}
  if ! redis_is_number "$__len"; then
    log_error "SLOWLOG LEN 返回非数字: $__len"
    return "$SK_ERR"
  fi
  if [ "$__len" -gt 0 ]; then
    __raw=$(redis_exec "$__inst" --no-raw SLOWLOG GET "$__limit") || return $?
    __entries=$(printf '%s\n' "$__raw" | tr -d '\r' | awk '
      function flush() {
        if (id != "") printf "%s\t%s\t%s\t%s\n", id, ts, dur, cmd
        id = ""; ts = ""; dur = ""; cmd = ""
      }
      /^[[:space:]]*[0-9]+[)] 1[)] [(]integer[)] [0-9]+/ {
        flush()
        s = $0
        sub(/^[[:space:]]*[0-9]+[)] 1[)] [(]integer[)] /, "", s)
        sub(/[^0-9].*$/, "", s)
        id = s
        next
      }
      /^[[:space:]]*2[)] [(]integer[)] [0-9]+/ {
        s = $0
        sub(/^[[:space:]]*2[)] [(]integer[)] /, "", s)
        sub(/[^0-9].*$/, "", s)
        ts = s
        next
      }
      /^[[:space:]]*3[)] [(]integer[)] [0-9]+/ {
        s = $0
        sub(/^[[:space:]]*3[)] [(]integer[)] /, "", s)
        sub(/[^0-9].*$/, "", s)
        dur = s
        next
      }
      /^[[:space:]]*4[)] 1[)] "/ {
        s = $0
        sub(/^[[:space:]]*4[)] 1[)] "/, "", s)
        sub(/"$/, "", s)
        cmd = s
        next
      }
      END { flush() }
    ')
  fi
  if [ "$__json" = "1" ]; then
    printf '{"length":%s,"entries":[' "$__len"
    local __first=1
    while IFS='	' read -r __id __ts __dur __cmd; do
      [ -n "$__id" ] || continue
      if [ "$__first" = "1" ]; then __first=0; else printf ','; fi
      printf '{"id":%s,"timestamp":%s,"duration_us":%s,"command":"%s","args_redacted":true}' \
        "$__id" "$__ts" "$__dur" "$(redis_json_escape "$__cmd")"
    done <<EOF
$__entries
EOF
    printf ']}\n'
  else
    if [ "$__len" -eq 0 ]; then
      printf '(slowlog empty)\n'
      return 0
    fi
    printf '%-8s %-12s %-14s %-20s %s\n' ID TIMESTAMP DURATION_US COMMAND ARGS
    while IFS='	' read -r __id __ts __dur __cmd; do
      [ -n "$__id" ] || continue
      printf '%-8s %-12s %-14s %-20s %s\n' "$__id" "$__ts" "$__dur" "$__cmd" "<redacted>"
    done <<EOF
$__entries
EOF
  fi
  return 0
}

rdtb_cmd redis "Redis 只读查询（info/memory/keyspace/replication/slowlog）" \
  "redis <info|memory|keyspace|replication|slowlog> [-i INSTANCE] [--json] [--limit N] [--timeout SEC]" \
  --group "巡检与诊断" --risk low
