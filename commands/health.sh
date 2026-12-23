#!/usr/bin/env bash
#
# health 子命令：基础健康巡检（--json 输出单行 JSON 汇总）。

cmd_health() {
  local __json=0 __scope="" __rc=0 __h_dir="" __h_count=0 __h_log=""
  cli_opt_init
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __scope=${SK_OPTS_LEFT[0]:-all}
  case "$__scope" in all | config | instance | runtime) ;; *) redis_suggest_action "$__scope" all config instance runtime; return "$SK_USAGE" ;; esac
  if [ "$__json" = "1" ]; then RDTB_CHECK_QUIET=1; export RDTB_CHECK_QUIET; fi
  redis_check_begin "Redis 健康巡检"
  if [ -n "${SHELLKIT_ROOT:-}" ] && [ -r "$SHELLKIT_ROOT/lib/bootstrap.sh" ]; then redis_check_ok "shellkit 已加载: ${SHELLKIT_ROOT}"; else redis_check_fail "shellkit 未加载"; fi
  if [ -f "${RDTB_ROOT:-$APP_ROOT}/VERSION" ]; then redis_check_ok "工程版本文件存在: $(tr -d '[:space:]' <"${RDTB_ROOT:-$APP_ROOT}/VERSION" 2>/dev/null || printf '?')"; else redis_check_fail "缺少 VERSION 文件"; fi
  __h_dir=$(redis_instance_dir) || __h_dir=""
  if [ -d "$__h_dir" ]; then __h_count=$(find "$__h_dir" -maxdepth 1 -name '*.conf' 2>/dev/null | redis_count_lines); fi
  if [ "$__h_count" -gt 0 ]; then redis_check_ok "已注册实例配置: ${__h_count} 个"; else redis_check_skip "尚未注册实例（redistoolbox instance add NAME）"; fi
  if redis_client_available; then redis_check_ok "客户端可用: $(redis_client_bin 2>/dev/null || printf '?')"; else redis_check_skip "未安装可用客户端（离线环境下相关功能跳过）"; fi
  __h_log=$(redis_conf RDTB_LOG_DIR "${HOME}/.local/share/redistoolbox/logs")
  if [ -d "$__h_log" ] && [ -w "$__h_log" ]; then redis_check_ok "日志目录可写: $__h_log"; else redis_check_warn "日志目录不可写: $__h_log"; fi
  redis_check_end || __rc=$?
  if [ "$__json" = "1" ]; then redis_check_summary_json; fi
  unset RDTB_CHECK_QUIET
  return "$__rc"
}

rdtb_cmd health "健康巡检（--json 单行汇总）" "health [all|config|instance|runtime] [--json]" \
  --group "巡检与诊断" --risk low
