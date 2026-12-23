#!/usr/bin/env bash
#
# restore 子命令：RDB 恢复（默认演练；--apply 才落盘）。

cmd_restore() {
  local __file="" __dest="" __name="" __apply="" __yes="" __force="" __help=""
  cli_opt_init
  cli_opt __rs_dest --dest 1
  cli_opt __rs_name --name 1
  cli_opt __rs_apply --apply
  cli_opt __rs_yes --yes -y
  cli_opt __rs_force --force -f
  cli_opt __rs_help --help -h
  cli_opts "$@" || return $?
  if [ "$__rs_help" = "1" ]; then
    printf '%s\n' '用法: redistoolbox restore <FILE.rdb> [--dest DIR] [--name dump.rdb] [--apply] [--yes] [--force]' '  默认演练（仅校验并打印恢复步骤）；--apply 才复制到目标目录。'
    return 0
  fi
  app_conf_load || return $?
  __file=${SK_OPTS_LEFT[0]:-}
  __dest=${__rs_dest:-}
  __name=${__rs_name:-dump.rdb}
  __apply=${__rs_apply:-}
  __yes=${__rs_yes:-}
  __force=${__rs_force:-}
  if [ -z "$__file" ]; then log_error "用法: redistoolbox restore <FILE.rdb> [--dest DIR] [--apply] [--yes]"; return "$SK_USAGE"; fi
  case "$__name" in '' | */* | . | ..) log_error "非法的目标文件名: $__name"; return "$SK_USAGE" ;; esac
  redis_backup_verify_file "$__file" || return $?
  if [ "$__apply" != "1" ]; then
    log_warn "演练模式（加 --apply 才执行文件恢复）"
    printf '%s\n' "# 1) 停止目标 Redis 实例（systemd stop / 容器 stop / 云实例按厂商流程）" \
      "# 2) 备份目标数据目录现有 RDB，确认没有写入进程" \
      "# 3) 将备份文件复制为: ${__dest:-<redis dir>}/$__name" \
      "# 4) 启动 Redis 并验证 PING / INFO persistence / 关键数据" \
      "# 提示：不要在线覆盖正在写入的实例；集群/哨兵环境需逐节点处理"
    return 0
  fi
  if [ -z "$__dest" ]; then log_error "--apply 需要 --dest DIR（Redis 数据目录）"; return "$SK_USAGE"; fi
  if [ ! -d "$__dest" ]; then log_error "目标目录不存在: $__dest"; return "$SK_PRECOND"; fi
  if [ ! -w "$__dest" ]; then log_error "目标目录不可写: $__dest"; return "$SK_PRECOND"; fi
  local __target="$__dest/$__name"
  if [ -e "$__target" ] && [ "$__force" != "1" ]; then
    log_error "目标文件已存在: ${__target}（加 --force 覆盖）"
    return "$SK_PRECOND"
  fi
  if [ "$__yes" != "1" ]; then
    if [ -t 0 ]; then
      redis_confirm_danger "restore $__file -> $__target" || { log_warn "已取消"; return 1; }
    else
      log_error "非交互恢复必须显式 --yes"
      return "$SK_PRECOND"
    fi
  fi
  if [ -e "$__target" ]; then
    fs_atomic_copy "$__target" "$__target.bak.$(redis_ts)" 2>/dev/null || true
  fi
  fs_atomic_copy "$__file" "$__target" || return "$SK_ERR"
  chmod 600 "$__target" 2>/dev/null || true
  log_ok "RDB 已复制到: $__target"
  log_warn "请停止/重启 Redis 使数据目录与新 RDB 生效（不要在线覆盖正在写入的实例）"
  printf '%s\n' "$__target"
  return 0
}

rdtb_cmd restore "从 RDB 备份恢复（默认演练，--apply 落盘）" "restore <FILE.rdb> [--dest DIR] [--name dump.rdb] [--apply] [--yes] [--force]" \
  --group "备份与恢复" --risk high
