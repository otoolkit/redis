#!/usr/bin/env bash
#
# redis 子命令：Redis 只读查询与拓扑/配置/采样。
# 动作：info | memory | keyspace | replication | slowlog | persistence | clients | latency
#       sentinel | cluster | config | audit | acl | scan | bigkeys | ttl | prefix

cmd_redis() {
  local __sub="" __rd_inst="" __rd_json=0 __rd_limit="" __rd_timeout="" __rd_help="" __rd_match="" __rd_count="" __rd_top="" RDTB_EXEC_TIMEOUT=""
  cli_opt_init
  cli_opt __rd_inst --instance -i 1
  cli_opt __rd_json --json
  cli_opt __rd_limit --limit 1
  cli_opt __rd_timeout --timeout 1
  cli_opt __rd_match --match 1
  cli_opt __rd_count --count 1
  cli_opt __rd_top --top 1
  cli_opt __rd_help --help -h
  cli_opts "$@" || return $?
  if [ "$__rd_help" = "1" ]; then
    printf '%s\n' '用法: redistoolbox redis <info|memory|keyspace|replication|slowlog|persistence|clients|latency|sentinel|cluster|config|audit|acl|scan|bigkeys|ttl|prefix> [-i INSTANCE] [--json] [--limit N] [--count N] [--top N] [--match PATTERN] [--timeout SEC]'
    return 0
  fi
  app_conf_load || return $?

  __sub=${SK_OPTS_LEFT[0]:-}
  if [ -z "$__sub" ]; then
    log_error "用法: redistoolbox redis <info|memory|keyspace|replication|slowlog|persistence|clients|latency|sentinel|cluster|config|audit|acl|scan|bigkeys|ttl|prefix> [-i INSTANCE] [--json]"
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
    persistence) _rdtb_redis_section_flat "$__rd_inst" persistence "$__rd_json" || __rst=$? ;;
    clients) _rdtb_redis_section_flat "$__rd_inst" clients "$__rd_json" || __rst=$? ;;
    latency) _rdtb_redis_latency "$__rd_inst" "${SK_OPTS_LEFT[1]:-latest}" "${SK_OPTS_LEFT[2]:-}" || __rst=$? ;;
    sentinel) _rdtb_redis_sentinel "$__rd_inst" "${SK_OPTS_LEFT[1]:-masters}" "${SK_OPTS_LEFT[2]:-}" || __rst=$? ;;
    cluster) _rdtb_redis_cluster "$__rd_inst" "${SK_OPTS_LEFT[1]:-info}" "$__rd_json" || __rst=$? ;;
    config) _rdtb_redis_config "$__rd_inst" "${SK_OPTS_LEFT[1]:-show}" "${SK_OPTS_LEFT[2]:-}" "$__rd_json" || __rst=$? ;;
    audit) _rdtb_redis_audit "$__rd_inst" "$__rd_json" || __rst=$? ;;
    acl) _rdtb_redis_acl "$__rd_inst" "${SK_OPTS_LEFT[1]:-whoami}" "${SK_OPTS_LEFT[2]:-}" || __rst=$? ;;
    scan) _rdtb_redis_scan "$__rd_inst" "$__rd_match" "$__rd_count" "$__rd_limit" "$__rd_json" || __rst=$? ;;
    bigkeys) _rdtb_redis_bigkeys "$__rd_inst" "$__rd_match" "$__rd_count" "$__rd_limit" "$__rd_top" "$__rd_json" || __rst=$? ;;
    ttl) _rdtb_redis_ttl "$__rd_inst" "$__rd_match" "$__rd_count" "$__rd_limit" "$__rd_json" || __rst=$? ;;
    prefix) _rdtb_redis_prefix "$__rd_inst" "$__rd_match" "$__rd_count" "$__rd_limit" "$__rd_top" "$__rd_json" || __rst=$? ;;
    *)
      redis_suggest_action "$__sub" info memory keyspace replication slowlog persistence clients latency sentinel cluster config audit acl scan bigkeys ttl prefix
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
      log_error "未知 INFO 分区: ${__section}（可用: all|default|server|clients|memory|persistence|stats|replication|cpu|commandstats|latencystats|errorstats|cluster|keyspace|modules）"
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

rdtb_cmd redis "Redis 只读查询、拓扑/配置审计与安全采样" \
  "redis <info|memory|keyspace|replication|slowlog|persistence|clients|latency|sentinel|cluster|config|audit|acl|scan|bigkeys|ttl|prefix> [-i INSTANCE] [--json] [--limit N] [--count N] [--top N] [--match PATTERN] [--timeout SEC]" \
  --group "巡检与诊断" --risk low

# ---------- 公共分区输出 ----------
_rdtb_redis_section_flat() {
  local __inst=${1:-} __section=${2:-} __json=${3:-0} __raw="" __clean="" __line="" __k="" __v=""
  local __out="{" __first=1
  __raw=$(redis_exec "$__inst" INFO "$__section") || return $?
  __clean=$(printf '%s\n' "$__raw" | tr -d '\r' | awk '/^[A-Za-z0-9_]+:/ { print }')
  if [ -z "$__clean" ]; then
    log_error "INFO $__section 返回为空或无法解析: $__inst"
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
      printf '%s: %s\n' "${__line%%:*}" "${__line#*:}"
    done <<EOF
$__clean
EOF
  fi
  return 0
}

# ---------- latency ----------
_rdtb_redis_latency() {
  local __inst=${1:-} __act=${2:-latest} __arg=${3:-} __raw=""
  local -a __cmd=()
  case "$__act" in
    latest) __cmd[0]="LATENCY"; __cmd[1]="LATEST" ;;
    doctor) __cmd[0]="LATENCY"; __cmd[1]="DOCTOR" ;;
    history)
      [ -n "$__arg" ] || { log_error "用法: redistoolbox redis latency history EVENT"; return "$SK_USAGE"; }
      __cmd[0]="LATENCY"; __cmd[1]="HISTORY"; __cmd[2]="$__arg"
      ;;
    *) log_error "未知 latency 动作: ${__act}（可用: latest|doctor|history EVENT）"; return "$SK_USAGE" ;;
  esac
  __raw=$(redis_exec "$__inst" --raw ${__cmd[@]+"${__cmd[@]}"}) || return $?
  printf '%s\n' "$__raw" | tr -d '\r'
  return 0
}

# ---------- sentinel ----------
_rdtb_redis_sentinel() {
  local __inst=${1:-} __act=${2:-masters} __arg=${3:-} __raw=""
  local -a __cmd=()
  case "$__act" in
    masters) __cmd[0]="SENTINEL"; __cmd[1]="masters" ;;
    master|replicas|sentinels|ckquorum|master-addr)
      [ -n "$__arg" ] || { log_error "用法: redistoolbox redis sentinel $__act NAME"; return "$SK_USAGE"; }
      case "$__arg" in *[!A-Za-z0-9_.-]*) log_error "master 名称非法: $__arg"; return "$SK_USAGE" ;; esac
      __cmd[0]="SENTINEL"
      case "$__act" in
        master) __cmd[1]="master"; __cmd[2]="$__arg" ;;
        replicas) __cmd[1]="replicas"; __cmd[2]="$__arg" ;;
        sentinels) __cmd[1]="sentinels"; __cmd[2]="$__arg" ;;
        ckquorum) __cmd[1]="ckquorum"; __cmd[2]="$__arg" ;;
        master-addr) __cmd[1]="get-master-addr-by-name"; __cmd[2]="$__arg" ;;
      esac
      ;;
    *) log_error "未知 sentinel 动作: ${__act}（可用: masters|master NAME|replicas NAME|sentinels NAME|ckquorum NAME|master-addr NAME）"; return "$SK_USAGE" ;;
  esac
  __raw=$(redis_exec "$__inst" --raw ${__cmd[@]+"${__cmd[@]}"}) || return $?
  printf '%s\n' "$__raw" | tr -d '\r'
  return 0
}

# ---------- cluster ----------
_rdtb_redis_cluster() {
  local __inst=${1:-} __act=${2:-info} __json=${3:-0} __raw="" __line="" __k="" __v="" __out="{" __first=1 __clean=""
  case "$__act" in
    info)
      __raw=$(redis_exec "$__inst" --raw CLUSTER INFO) || return $?
      __clean=$(printf '%s\n' "$__raw" | tr -d '\r' | awk '/^[A-Za-z0-9_]+:/ { print }')
      if [ -z "$__clean" ]; then log_error "CLUSTER INFO 返回为空或无法解析: $__inst"; return "$SK_ERR"; fi
      if [ "$__json" = "1" ]; then
        while IFS= read -r __line; do
          __k=${__line%%:*}; __v=${__line#*:}
          if [ "$__first" = "1" ]; then __first=0; else __out="$__out,"; fi
          __out="$__out\"$(redis_json_escape "$__k")\":\"$(redis_json_escape "$__v")\""
        done <<EOF
$__clean
EOF
        __out="$__out}"
        printf '%s\n' "$__out"
      else
        while IFS= read -r __line; do printf '%s: %s\n' "${__line%%:*}" "${__line#*:}"; done <<EOF
$__clean
EOF
      fi
      ;;
    nodes) __raw=$(redis_exec "$__inst" --raw CLUSTER NODES) || return $?; printf '%s\n' "$__raw" | tr -d '\r' ;;
    slots) __raw=$(redis_exec "$__inst" --raw CLUSTER SLOTS) || return $?; printf '%s\n' "$__raw" | tr -d '\r' ;;
    *) log_error "未知 cluster 动作: ${__act}（可用: info|nodes|slots）"; return "$SK_USAGE" ;;
  esac
  return 0
}

# ---------- config ----------
_rdtb_redis_config() {
  local __inst=${1:-} __act=${2:-show} __arg=${3:-} __json=${4:-0} __raw="" __pairs="" __k="" __v="" __line=""
  local __out="{" __first=1 __file="" __info=""
  case "$__act" in
    get)
      [ -n "$__arg" ] || { log_error "用法: redistoolbox redis config get PATTERN"; return "$SK_USAGE"; }
      __raw=$(redis_exec "$__inst" --raw CONFIG GET "$__arg") || return $?
      __pairs=$(printf '%s\n' "$__raw" | tr -d '\r' | awk 'NR % 2 == 1 { k=$0; next } { print k "\t" $0 }')
      ;;
    show)
      __info=$(redis_exec "$__inst" INFO server) || return $?
      __file=$(printf '%s\n' "$__info" | tr -d '\r' | awk -F: '$1 == "config_file" { sub(/^[[:space:]]+/, "", $2); print $2; exit }')
      if [ -n "$__file" ] && [ -r "$__file" ]; then
        if [ "$__json" = "1" ]; then
          log_error "config show 读取配置文件时不支持 --json（请用 config get）"
          return "$SK_USAGE"
        fi
        awk '{
          line=$0
          if (line ~ /^[[:space:]]*(requirepass|masterauth)[[:space:]]+/) {
            sub(/[[:space:]]+[^[:space:]]+[[:space:]]*$/, " <redacted>", line)
          } else if (line ~ /^[[:space:]]*sentinel[[:space:]]+auth-pass[[:space:]]+/) {
            n=split(line,a,/[[:space:]]+/); line="sentinel auth-pass " a[3] " <redacted>"
          } else if (line ~ /^[[:space:]]*auth-pass[[:space:]]+/) {
            sub(/[[:space:]]+[^[:space:]]+[[:space:]]*$/, " <redacted>", line)
          }
          print line
        }' "$__file"
        return 0
      fi
      __raw=$(redis_exec "$__inst" --raw CONFIG GET '*') || return $?
      __pairs=$(printf '%s\n' "$__raw" | tr -d '\r' | awk 'NR % 2 == 1 { k=$0; next } { print k "\t" $0 }')
      ;;
    *) log_error "未知 config 动作: ${__act}（可用: show|get PATTERN）"; return "$SK_USAGE" ;;
  esac
  if [ -z "$__pairs" ]; then log_error "CONFIG 返回为空或不可用: $__inst"; return "$SK_ERR"; fi
  if [ "$__json" = "1" ]; then
    while IFS=$'\t' read -r __k __v; do
      [ -n "$__k" ] || continue
      case "$(printf '%s' "$__k" | tr 'A-Z' 'a-z')" in
        requirepass|masterauth|auth-pass) __v="<redacted>" ;;
      esac
      if [ "$__first" = "1" ]; then __first=0; else __out="$__out,"; fi
      __out="$__out\"$(redis_json_escape "$__k")\":\"$(redis_json_escape "$__v")\""
    done <<EOF
$__pairs
EOF
    __out="$__out}"
    printf '%s\n' "$__out"
  else
    while IFS=$'\t' read -r __k __v; do
      [ -n "$__k" ] || continue
      case "$(printf '%s' "$__k" | tr 'A-Z' 'a-z')" in
        requirepass|masterauth|auth-pass) __v="<redacted>" ;;
      esac
      printf '%s: %s\n' "$__k" "$__v"
    done <<EOF
$__pairs
EOF
  fi
  return 0
}

# ---------- audit ----------
_rdtb_redis_audit() {
  local __inst=${1:-} __json=${2:-0} __raw="" __pairs="" __out="" __bind="" __val=""
  if [ "$__json" = "1" ]; then RDTB_CHECK_QUIET=1; export RDTB_CHECK_QUIET; fi
  redis_check_begin "Redis 配置审计"
  __raw=$(redis_exec "$__inst" --raw CONFIG GET '*') || __raw=""
  if [ -z "$__raw" ]; then
    redis_check_skip "无法通过 CONFIG GET 读取配置（可能被禁用/无权限）"
  else
    __pairs=$(printf '%s\n' "$__raw" | tr -d '\r' | awk 'NR % 2 == 1 { k=$0; next } { print k "\t" $0 }')
    __val=$(printf '%s\n' "$__pairs" | awk -F '\t' '$1 == "protected-mode" { print $2; exit }')
    case "$(printf '%s' "$__val" | tr 'A-Z' 'a-z')" in
      yes) redis_check_ok "protected-mode = yes" ;;
      no) redis_check_fail "protected-mode = no（建议开启）" ;;
      *) redis_check_skip "protected-mode 未获取到" ;;
    esac
    __bind=$(printf '%s\n' "$__pairs" | awk -F '\t' '$1 == "bind" { print $2; exit }')
    case "$__bind" in
      *0.0.0.0* | *'*'* | '') redis_check_warn "bind = ${__bind:-<empty>}（可能暴露到非本机网卡）" ;;
      *) redis_check_ok "bind = $__bind" ;;
    esac
    __val=$(printf '%s\n' "$__pairs" | awk -F '\t' '$1 == "requirepass" { print $2; exit }')
    if [ -n "$__val" ]; then redis_check_ok "requirepass 已设置"; else redis_check_warn "requirepass 未设置（建议使用 ACL 或网络隔离）"; fi
    __val=$(printf '%s\n' "$__pairs" | awk -F '\t' '$1 == "appendonly" { print $2; exit }')
    case "$(printf '%s' "$__val" | tr 'A-Z' 'a-z')" in
      yes) redis_check_ok "appendonly = yes" ;;
      no) redis_check_skip "appendonly = no（按业务确认持久化策略）" ;;
      *) redis_check_skip "appendonly 未获取到" ;;
    esac
    __val=$(printf '%s\n' "$__pairs" | awk -F '\t' '$1 == "maxmemory" { print $2; exit }')
    if [ "$__val" = "0" ] || [ -z "$__val" ]; then redis_check_warn "maxmemory 未设置（内存上限不受控）"; else redis_check_ok "maxmemory = $__val"; fi
  fi
  local __rc=0
  redis_check_end || __rc=$?
  if [ "$__json" = "1" ]; then redis_check_summary_json; fi
  unset RDTB_CHECK_QUIET
  return "$__rc"
}

# ---------- acl ----------
_rdtb_redis_acl() {
  local __inst=${1:-} __act=${2:-whoami} __arg=${3:-} __raw=""
  local -a __cmd=()
  case "$__act" in
    whoami) __cmd[0]="ACL"; __cmd[1]="WHOAMI" ;;
    list) __cmd[0]="ACL"; __cmd[1]="LIST" ;;
    cat)
      __cmd[0]="ACL"; __cmd[1]="CAT"; [ -n "$__arg" ] && __cmd[2]="$__arg"
      ;;
    getuser)
      [ -n "$__arg" ] || { log_error "用法: redistoolbox redis acl getuser USER"; return "$SK_USAGE"; }
      case "$__arg" in *[!A-Za-z0-9_.-@]*) log_error "用户名非法: $__arg"; return "$SK_USAGE" ;; esac
      __cmd[0]="ACL"; __cmd[1]="GETUSER"; __cmd[2]="$__arg"
      ;;
    *) log_error "未知 acl 动作: ${__act}（可用: whoami|list|cat [CATEGORY]|getuser USER）"; return "$SK_USAGE" ;;
  esac
  __raw=$(redis_exec "$__inst" --raw ${__cmd[@]+"${__cmd[@]}"}) || return $?
  printf '%s\n' "$__raw" | tr -d '\r' | sed -E 's/#[0-9A-Fa-f]+/#<redacted>/g'
  return 0
}

# ---------- SCAN 采样基础 ----------
_rdtb_redis_scan_sample() {
  local __inst=${1:-} __match=${2:-} __count=${3:-} __max=${4:-} __outfile=${5:-}
  local __cursor="0" __out="" __newcursor="" __total=0 __iters=0 __lines=0
  [ -n "$__count" ] || __count=100
  [ -n "$__max" ] || __max=100
  case "$__count" in '' | *[!0-9]*) log_error "--count 必须为正整数: $__count"; return "$SK_USAGE" ;; esac
  case "$__max" in '' | *[!0-9]*) log_error "--limit/采样数必须为正整数: $__max"; return "$SK_USAGE" ;; esac
  if [ "$__count" -lt 1 ] || [ "$__count" -gt 10000 ]; then log_error "--count 必须在 1..10000: $__count"; return "$SK_USAGE"; fi
  if [ "$__max" -lt 1 ] || [ "$__max" -gt 10000 ]; then log_error "--limit/采样数必须在 1..10000: $__max"; return "$SK_USAGE"; fi
  : > "$__outfile" || { log_error "无法写临时文件: $__outfile"; return "$SK_ERR"; }
  while :; do
    if [ -n "$__match" ]; then
      __out=$(redis_exec "$__inst" --raw SCAN "$__cursor" MATCH "$__match" COUNT "$__count") || return $?
    else
      __out=$(redis_exec "$__inst" --raw SCAN "$__cursor" COUNT "$__count") || return $?
    fi
    __newcursor=$(printf '%s\n' "$__out" | awk 'NR==1 { print; exit }')
    case "$__newcursor" in '' | *[!0-9]*) log_error "SCAN 返回游标非法: $__newcursor"; return "$SK_ERR" ;; esac
    printf '%s\n' "$__out" | awk 'NR>1 && length($0)>0 { print }' >> "$__outfile"
    __total=$(wc -l < "$__outfile" | tr -d ' ')
    __iters=$((__iters + 1))
    __cursor=$__newcursor
    if [ "$__cursor" = "0" ] || [ "$__total" -ge "$__max" ] || [ "$__iters" -ge 1000 ]; then break; fi
  done
  if [ "$__total" -gt "$__max" ]; then
    awk -v n="$__max" 'NR<=n { print }' "$__outfile" > "$__outfile.tmp" && mv "$__outfile.tmp" "$__outfile"
  fi
  return 0
}

_rdtb_redis_scan() {
  local __inst=${1:-} __match=${2:-} __count=${3:-} __limit=${4:-} __json=${5:-0}
  local __tmp="" __key="" __first=1
  [ -n "$__limit" ] || __limit=100
  __tmp=$(mktemp "${TMPDIR:-/tmp}/redistoolbox-scan.XXXXXX") || return "$SK_ERR"
  if ! _rdtb_redis_scan_sample "$__inst" "$__match" "$__count" "$__limit" "$__tmp"; then
    rm -f "$__tmp"; return "$SK_ERR"
  fi
  if [ "$__json" = "1" ]; then
    printf '{"keys":['
    while IFS= read -r __key || [ -n "$__key" ]; do
      [ -n "$__key" ] || continue
      if [ "$__first" = "1" ]; then __first=0; else printf ','; fi
      printf '"%s"' "$(redis_json_escape "$__key")"
    done < "$__tmp"
    printf ']}\n'
  else
    cat "$__tmp"
  fi
  rm -f "$__tmp"
  return 0
}

_rdtb_redis_bigkeys() {
  local __inst=${1:-} __match=${2:-} __count=${3:-} __sample=${4:-} __top=${5:-} __json=${6:-0}
  local __tmp="" __res="" __key="" __type="" __size="" __cmd="" __line="" __first=1
  [ -n "$__sample" ] || __sample=500
  [ -n "$__top" ] || __top=10
  case "$__top" in '' | *[!0-9]*) log_error "--top 必须为正整数: $__top"; return "$SK_USAGE" ;; esac
  if [ "$__top" -lt 1 ] || [ "$__top" -gt 100 ]; then log_error "--top 必须在 1..100: $__top"; return "$SK_USAGE"; fi
  __tmp=$(mktemp "${TMPDIR:-/tmp}/redistoolbox-scan.XXXXXX") || return "$SK_ERR"
  __res=$(mktemp "${TMPDIR:-/tmp}/redistoolbox-bigkeys.XXXXXX") || { rm -f "$__tmp"; return "$SK_ERR"; }
  if ! _rdtb_redis_scan_sample "$__inst" "$__match" "$__count" "$__sample" "$__tmp"; then
    rm -f "$__tmp" "$__res"; return "$SK_ERR"
  fi
  while IFS= read -r __key || [ -n "$__key" ]; do
    [ -n "$__key" ] || continue
    __type=$(redis_exec "$__inst" --raw TYPE "$__key" 2>/dev/null) || continue
    __type=$(printf '%s' "$__type" | tr -d '\r\n')
    __cmd=""
    case "$__type" in
      string) __cmd=STRLEN ;; hash) __cmd=HLEN ;; list) __cmd=LLEN ;; set) __cmd=SCARD ;; zset) __cmd=ZCARD ;; stream) __cmd=XLEN ;; *) __cmd="" ;;
    esac
    if [ -n "$__cmd" ]; then
      __size=$(redis_exec "$__inst" --raw "$__cmd" "$__key" 2>/dev/null) || __size=0
      __size=$(printf '%s' "$__size" | tr -d '\r\n')
    else
      __size=0
    fi
    redis_is_number "$__size" || __size=0
    printf '%s\t%s\t%s\n' "$__size" "$__type" "$__key" >> "$__res"
  done < "$__tmp"
  rm -f "$__tmp"
  local __sorted=""
  __sorted=$(sort -rn -k1,1 "$__res" | awk -v n="$__top" 'NR<=n { print }')
  rm -f "$__res"
  if [ "$__json" = "1" ]; then
    printf '{"keys":['
    while IFS=$'\t' read -r __size __type __key; do
      [ -n "$__key" ] || continue
      if [ "$__first" = "1" ]; then __first=0; else printf ','; fi
      printf '{"size":%s,"type":"%s","key":"%s"}' "$__size" "$(redis_json_escape "$__type")" "$(redis_json_escape "$__key")"
    done <<EOF
$__sorted
EOF
    printf ']}\n'
  else
    printf '%-12s %-10s %s\n' SIZE TYPE KEY
    while IFS=$'\t' read -r __size __type __key; do
      [ -n "$__key" ] || continue
      printf '%-12s %-10s %s\n' "$__size" "$__type" "$__key"
    done <<EOF
$__sorted
EOF
  fi
  return 0
}

_rdtb_redis_ttl() {
  local __inst=${1:-} __match=${2:-} __count=${3:-} __sample=${4:-} __json=${5:-0}
  local __tmp="" __key="" __ttl="" __b_lt1h=0 __b_1h24h=0 __b_1d7d=0 __b_gt7d=0 __b_nottl=0 __b_missing=0
  [ -n "$__sample" ] || __sample=500
  __tmp=$(mktemp "${TMPDIR:-/tmp}/redistoolbox-scan.XXXXXX") || return "$SK_ERR"
  if ! _rdtb_redis_scan_sample "$__inst" "$__match" "$__count" "$__sample" "$__tmp"; then
    rm -f "$__tmp"; return "$SK_ERR"
  fi
  while IFS= read -r __key || [ -n "$__key" ]; do
    [ -n "$__key" ] || continue
    __ttl=$(redis_exec "$__inst" --raw TTL "$__key" 2>/dev/null) || __ttl=-2
    __ttl=$(printf '%s' "$__ttl" | tr -d '\r\n')
    case "$__ttl" in
      -1) __b_nottl=$((__b_nottl + 1)) ;;
      '' | *[!0-9]*) __b_missing=$((__b_missing + 1)) ;;
      *)
        if [ "$__ttl" -lt 3600 ]; then __b_lt1h=$((__b_lt1h + 1))
        elif [ "$__ttl" -lt 86400 ]; then __b_1h24h=$((__b_1h24h + 1))
        elif [ "$__ttl" -lt 604800 ]; then __b_1d7d=$((__b_1d7d + 1))
        else __b_gt7d=$((__b_gt7d + 1))
        fi
        ;;
    esac
  done < "$__tmp"
  rm -f "$__tmp"
  if [ "$__json" = "1" ]; then
    printf '{"lt_1h":%s,"1h_24h":%s,"1d_7d":%s,"gt_7d":%s,"no_ttl":%s,"missing":%s}\n' "$__b_lt1h" "$__b_1h24h" "$__b_1d7d" "$__b_gt7d" "$__b_nottl" "$__b_missing"
  else
    printf '%-12s %s\n' BUCKET COUNT
    printf '%-12s %s\n' lt_1h "$__b_lt1h"
    printf '%-12s %s\n' 1h_24h "$__b_1h24h"
    printf '%-12s %s\n' 1d_7d "$__b_1d7d"
    printf '%-12s %s\n' gt_7d "$__b_gt7d"
    printf '%-12s %s\n' no_ttl "$__b_nottl"
    printf '%-12s %s\n' missing "$__b_missing"
  fi
  return 0
}

_rdtb_redis_prefix() {
  local __inst=${1:-} __match=${2:-} __count=${3:-} __sample=${4:-} __top=${5:-} __json=${6:-0}
  local __tmp="" __prefixes="" __tmp2="" __key="" __prefix="" __line="" __pfx="" __cnt="" __first=1
  [ -n "$__sample" ] || __sample=500
  [ -n "$__top" ] || __top=10
  case "$__top" in '' | *[!0-9]*) log_error "--top 必须为正整数: $__top"; return "$SK_USAGE" ;; esac
  if [ "$__top" -lt 1 ] || [ "$__top" -gt 100 ]; then log_error "--top 必须在 1..100: $__top"; return "$SK_USAGE"; fi
  __tmp=$(mktemp "${TMPDIR:-/tmp}/redistoolbox-scan.XXXXXX") || return "$SK_ERR"
  __tmp2=$(mktemp "${TMPDIR:-/tmp}/redistoolbox-prefix.XXXXXX") || { rm -f "$__tmp"; return "$SK_ERR"; }
  if ! _rdtb_redis_scan_sample "$__inst" "$__match" "$__count" "$__sample" "$__tmp"; then
    rm -f "$__tmp" "$__tmp2"; return "$SK_ERR"
  fi
  while IFS= read -r __key || [ -n "$__key" ]; do
    [ -n "$__key" ] || continue
    case "$__key" in
      *:*) __prefix=${__key%%:*} ;;
      *) __prefix="(no-prefix)" ;;
    esac
    printf '%s\n' "$__prefix" >> "$__tmp2"
  done < "$__tmp"
  rm -f "$__tmp"
  __prefixes=$(sort "$__tmp2" | uniq -c | sort -rn | awk -v n="$__top" 'NR<=n { c=$1; $1=""; sub(/^[[:space:]]+/, ""); print c "\t" $0 }')
  rm -f "$__tmp2"
  if [ "$__json" = "1" ]; then
    printf '{"prefixes":['
    while IFS=$'\t' read -r __cnt __pfx; do
      [ -n "$__pfx" ] || continue
      if [ "$__first" = "1" ]; then __first=0; else printf ','; fi
      printf '{"prefix":"%s","count":%s}' "$(redis_json_escape "$__pfx")" "$__cnt"
    done <<EOF
$__prefixes
EOF
    printf ']}\n'
  else
    printf '%-10s %s\n' COUNT PREFIX
    while IFS=$'\t' read -r __cnt __pfx; do
      [ -n "$__pfx" ] || continue
      printf '%-10s %s\n' "$__cnt" "$__pfx"
    done <<EOF
$__prefixes
EOF
  fi
  return 0
}
