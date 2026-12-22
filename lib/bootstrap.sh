#!/usr/bin/env bash
#
# bootstrap.sh —— RedisToolbox 基础层入口（给别人引用的唯一入口）。
# 只装配能力，不装配界面；公开 API（redis_* / rdtb_*）破坏性改动会升 RDTB_API_VERSION。

__rdtb_self=${BASH_SOURCE[0]}
while [ -L "$__rdtb_self" ]; do
  __rdtb_linkdir=$(cd -P "$(dirname "$__rdtb_self")" &>/dev/null && pwd)
  __rdtb_self=$(readlink "$__rdtb_self")
  case "$__rdtb_self" in
    /*) ;;
    *) __rdtb_self="$__rdtb_linkdir/$__rdtb_self" ;;
  esac
done
RDTB_ROOT="$(cd -P "$(dirname "$__rdtb_self")/.." &>/dev/null && pwd)"
export RDTB_ROOT
unset __rdtb_self __rdtb_linkdir

RDTB_HOME="${RDTB_HOME:-$RDTB_ROOT}"
export RDTB_HOME

RDTB_API_VERSION=1
export RDTB_API_VERSION

. "$RDTB_ROOT/lib/find_shellkit.sh"
if ! load_shellkit "$RDTB_ROOT" "$RDTB_HOME"; then
  return 3 2>/dev/null || exit 3
fi

. "$RDTB_ROOT/lib/redis.sh"
. "$RDTB_ROOT/lib/registry.sh"

if ! declare -F _t >/dev/null 2>&1; then
  _t() { printf '%s' "${1:-}"; }
fi
