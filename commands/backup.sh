#!/usr/bin/env bash
#
# backup 子命令：RDB 备份。动作：create | list | verify

cmd_backup() {
  local __act="" __inst="" __outdir="" __tag="" __file=""
  cli_opt_init
  cli_opt __bk_inst --instance -i 1
  cli_opt __bk_out --out -o 1
  cli_opt __bk_tag --tag -t 1
  cli_opt __bk_help --help -h
  cli_opts "$@" || return $?
  if [ "$__bk_help" = "1" ]; then
    printf '%s\n' '用法: redistoolbox backup <create|list|verify> [-i INSTANCE] [-o DIR] [--tag TAG]' '      redistoolbox backup verify <FILE.rdb>'
    return 0
  fi
  app_conf_load || return $?
  __act=${SK_OPTS_LEFT[0]:-list}
  case "$__act" in
    create) _rdtb_backup_create "$__bk_inst" "$__bk_out" "$__bk_tag" ;;
    list) _rdtb_backup_list "$__bk_out" ;;
    verify) _rdtb_backup_verify "${SK_OPTS_LEFT[1]:-}" ;;
    *)
      redis_suggest_action "$__act" create list verify
      return "$SK_USAGE"
      ;;
  esac
}

_rdtb_backup_create() {
  local __instarg=${1:-} __outdir=${2:-} __tag=${3:-} __inst="" __dir="" __file=""
  local __f="" __host="" __port="" __size="" __sha="" __rc=0
  __inst=$(redis_pick_instance "$__instarg") || return $?
  __dir=${__outdir:-$(redis_conf RDTB_BACKUP_DIR "$HOME/.local/share/redistoolbox/backups")}
  fs_ensure_dir "$__dir" 700 || return "$SK_ERR"
  if [ -n "$__tag" ]; then
    redis_validated validate_single_line "$__tag" || return $?
    case "$__tag" in */*) log_error "tag 不能包含斜杠: $__tag"; return "$SK_USAGE" ;; esac
  fi
  __file="$__dir/$__inst${__tag:+-$__tag}-$(redis_ts).rdb"
  if [ -e "$__file" ]; then __file="$__dir/$__inst${__tag:+-$__tag}-$(redis_ts)-$$.rdb"; fi
  if [ -e "$__file" ]; then log_error "备份文件已存在: $__file"; return "$SK_PRECOND"; fi
  log_info "导出 RDB 备份: $__inst -> $__file"
  redis_dump_rdb "$__inst" "$__file" || { __rc=$?; rm -f "$__file"; return "$__rc"; }
  chmod 600 "$__file" 2>/dev/null || true
  __f=$(redis_instance_file "$__inst") || { rm -f "$__file"; return "$SK_ERR"; }
  __host=$(redis_profile_get "$__f" RDTB_HOST "127.0.0.1")
  __port=$(redis_profile_get "$__f" RDTB_PORT "6379")
  __size=$(wc -c < "$__file" | tr -d ' ')
  __sha=$(os_sha256 "$__file" 2>/dev/null || true)
  if [ -z "$__sha" ]; then log_error "无法计算备份 sha256: $__file"; return "$SK_ERR"; fi
  fs_atomic_write "$__file.manifest" "time=$(redis_ts)
instance=$__inst
host=$__host
port=$__port
file=$(basename "$__file")
size_bytes=$__size
sha256=$__sha
" 600 || return "$SK_ERR"
  log_ok "备份完成: $__file"
  printf '%s\n' "$__file"
  return 0
}

_rdtb_backup_list() {
  local __outdir=${1:-} __dir="" __m="" __f="" __time="" __inst="" __size="" __sha=""
  __dir=${__outdir:-$(redis_conf RDTB_BACKUP_DIR "$HOME/.local/share/redistoolbox/backups")}
  printf '%-44s %-16s %-18s %-12s %s\n' FILE INSTANCE TIME SIZE_BYTES SHA256
  [ -d "$__dir" ] || return 0
  for __m in "$__dir"/*.rdb.manifest; do
    [ -e "$__m" ] || continue
    __f=$(awk -F= '$1 == "file" { print $2; exit }' "$__m")
    __inst=$(awk -F= '$1 == "instance" { print $2; exit }' "$__m")
    __time=$(awk -F= '$1 == "time" { print $2; exit }' "$__m")
    __size=$(awk -F= '$1 == "size_bytes" { print $2; exit }' "$__m")
    __sha=$(awk -F= '$1 == "sha256" { print $2; exit }' "$__m")
    printf '%-44s %-16s %-18s %-12s %s\n' "${__f:--}" "${__inst:--}" "${__time:--}" "${__size:--}" "${__sha:--}"
  done
  return 0
}

_rdtb_backup_verify() {
  local __file=${1:-}
  if [ -z "$__file" ]; then log_error "用法: redistoolbox backup verify <FILE.rdb>"; return "$SK_USAGE"; fi
  redis_backup_verify_file "$__file" || return $?
  log_ok "备份校验通过: $__file"
  printf 'verify ok: %s\n' "$__file"
  return 0
}

rdtb_cmd backup "Redis RDB 备份（create/list/verify）" "backup [create|list|verify FILE] [-i INSTANCE] [-o DIR] [--tag TAG]" \
  --group "备份与恢复" --risk medium
