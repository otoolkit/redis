#!/usr/bin/env bash
# Redis 扩展能力测试：哨兵/集群/配置/审计/ACL/采样/备份恢复（mock redis-cli）。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

ENTRY="$TEST_ROOT/bin/redistoolbox"
export HOME="$TEST_TMP_ROOT/home-redis-ops"
mkdir -p "$HOME" "$TEST_TMP_ROOT/mockbin-redis-ops"
MOCK_LOG="$TEST_TMP_ROOT/redis-cli-ops.log"
export MOCK_LOG
CRED="$TEST_TMP_ROOT/redis-ops.pass"
printf 'S3CRETPASS\n' > "$CRED"
chmod 600 "$CRED"

cat > "$TEST_TMP_ROOT/mockbin-redis-ops/redis-cli" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_LOG"
prev=""
for a in "$@"; do
  if [ "$prev" = "--rdb" ]; then
    if [ "${MOCK_RDB_FAIL:-0}" = "1" ]; then exit 1; fi
    printf 'REDIS0011-fake-rdb\n' > "$a"; exit 0
  fi
  prev="$a"
done
port="6379"
while [ $# -gt 0 ]; do
  case "$1" in
    -h|-p|-n|--user|--cacert|--cert|--key)
      if [ "$1" = "-p" ]; then port="$2"; fi
      shift 2
      ;;
    --no-auth-warning|--no-raw|--raw|--tls) shift ;;
    *) break ;;
  esac
done
cmd="${1:-}"
sub="${2:-}"
arg="${3:-}"
case "$cmd" in
  INFO)
    case "$sub" in
      server) printf '# Server\r\nredis_version:7.2.4\r\nconfig_file:/nonexistent/redis.conf\r\n' ;;
      persistence) printf '# Persistence\r\nrdb_last_bgsave_status:ok\r\nrdb_last_save_time:1700000000\r\naof_enabled:0\r\n' ;;
      clients) printf '# Clients\r\nconnected_clients:3\r\nblocked_clients:0\r\n' ;;
      *) printf '# Server\r\nredis_version:7.2.4\r\n' ;;
    esac
    ;;
  CONFIG)
    if [ "$sub" = "GET" ]; then
      case "$arg" in
        maxmemory) printf 'maxmemory\n0\n' ;;
        requirepass) printf 'requirepass\ntopsecret\n' ;;
        *) printf 'protected-mode\nyes\nbind\n127.0.0.1 ::1\nrequirepass\ntopsecret\nappendonly\nyes\nmaxmemory\n0\n' ;;
      esac
    fi
    ;;
  SENTINEL)
    case "$sub" in
      masters) printf 'mymaster\n10.0.0.1\n6379\n' ;;
      master) printf 'name\nmymaster\nip\n10.0.0.1\nport\n6379\n' ;;
      get-master-addr-by-name) printf '10.0.0.1\n6379\n' ;;
      *) printf 'ok\n' ;;
    esac
    ;;
  CLUSTER)
    case "$sub" in
      INFO) printf 'cluster_state:ok\r\ncluster_slots_assigned:16384\r\ncluster_known_nodes:3\r\n' ;;
      NODES) printf 'abc 10.0.0.1:6379@16379 myself,master - 0 0 1 connected 0-16383\n' ;;
      SLOTS) printf '0\n16383\n10.0.0.1\n6379\n' ;;
    esac
    ;;
  ACL)
    case "$sub" in
      WHOAMI) printf 'default\n' ;;
      LIST) printf 'user default on nopass ~* &* +@all #aabbccddeeff\n' ;;
      GETUSER) printf 'flags\non\npasswords\n#aabbccddeeff\n' ;;
      CAT) printf 'keyspace\nread\nwrite\n' ;;
    esac
    ;;
  LATENCY)
    case "$sub" in
      LATEST) printf 'event\ncommand\n' ;;
      DOCTOR) printf 'Dave, I have observed latency spikes.\n' ;;
      HISTORY) printf '1700000000\n100\n' ;;
    esac
    ;;
  SCAN)
    if [ "$sub" = "0" ]; then printf '7\nuser:1\nuser:2\n'; else printf '0\nsession:1\n'; fi
    ;;
  TYPE)
    case "$sub" in user:1) printf 'string\n' ;; user:2) printf 'hash\n' ;; session:1) printf 'string\n' ;; *) printf 'none\n' ;; esac
    ;;
  STRLEN)
    case "$sub" in user:1) printf '100\n' ;; session:1) printf '5\n' ;; *) printf '0\n' ;; esac
    ;;
  HLEN)
    case "$sub" in user:2) printf '20\n' ;; *) printf '0\n' ;; esac
    ;;
  TTL)
    case "$sub" in user:1) printf '1800\n' ;; user:2) printf '90000\n' ;; session:1) printf -- '-1\n' ;; *) printf -- '-2\n' ;; esac
    ;;
  *) printf 'ERR unknown command\n'; exit 1 ;;
esac
SH
chmod +x "$TEST_TMP_ROOT/mockbin-redis-ops/redis-cli"
export PATH="$TEST_TMP_ROOT/mockbin-redis-ops:$PATH"

assert_exit_code 0 "$ENTRY" instance add demo --host 127.0.0.1 --port 6379 --user monitor --credential-file "$CRED"
assert_exit_code 0 "$ENTRY" instance use demo

# CASE: persistence / clients / latency
out=$("$ENTRY" redis persistence 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis persistence
assert_contains "$out" "rdb_last_bgsave_status: ok" "persistence status"
out=$("$ENTRY" redis clients --json 2>/dev/null)
assert_contains "$out" '"connected_clients":"3"' "clients json"
out=$("$ENTRY" redis latency latest 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis latency latest
assert_contains "$out" "command" "latency latest output"

# CASE: sentinel / cluster
out=$("$ENTRY" redis sentinel masters -i demo 2>/dev/null) || true
# 当前实例是普通实例，mock 不区分模式，会直接返回 fixture
out=$("$ENTRY" redis sentinel master-addr mymaster 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis sentinel master-addr mymaster
assert_contains "$out" "10.0.0.1" "sentinel master addr ip"
assert_contains "$out" "6379" "sentinel master addr port"
out=$("$ENTRY" redis cluster info --json 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis cluster info
assert_contains "$out" '"cluster_state":"ok"' "cluster state json"
out=$("$ENTRY" redis cluster nodes 2>/dev/null)
assert_contains "$out" "myself,master" "cluster nodes output"

# CASE: config get/show 与脱敏、audit
out=$("$ENTRY" redis config get maxmemory 2>/dev/null)
assert_contains "$out" "maxmemory: 0" "config get maxmemory"
out=$("$ENTRY" redis config get requirepass 2>/dev/null)
assert_contains "$out" "requirepass: <redacted>" "config get redacts password"
assert_not_contains "$out" "topsecret" "config get must not leak password"
out=$("$ENTRY" redis config show 2>/dev/null)
assert_contains "$out" "protected-mode: yes" "config show runtime fallback"
assert_not_contains "$out" "topsecret" "config show must not leak password"
out=$("$ENTRY" redis audit 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis audit
assert_contains "$out" "protected-mode = yes" "audit protected-mode ok"
assert_contains "$out" "requirepass 已设置" "audit requirepass ok"
assert_contains "$out" "maxmemory 未设置" "audit maxmemory warn"
out=$("$ENTRY" redis audit --json 2>/dev/null)
assert_contains "$out" '"warn"' "audit json summary"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "audit --json invalid JSON"
fi

# CASE: acl
out=$("$ENTRY" redis acl whoami 2>/dev/null)
assert_eq "default" "$out" "acl whoami"
out=$("$ENTRY" redis acl list 2>/dev/null)
assert_contains "$out" "#<redacted>" "acl list redacts password hash"
assert_not_contains "$out" "#aabbccddeeff" "acl list must not leak hash"
out=$("$ENTRY" redis acl check 2>/dev/null || true)
assert_exit_code 2 "$ENTRY" redis acl nonsense

# CASE: scan / bigkeys / ttl / prefix
out=$("$ENTRY" redis scan --limit 10 --count 2 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis scan --limit 10 --count 2
assert_contains "$out" "user:1" "scan returns sampled keys"
assert_contains "$out" "session:1" "scan crosses cursor"
out=$("$ENTRY" redis scan --limit 10 --json 2>/dev/null)
assert_contains "$out" '"keys"' "scan json keys"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "scan --json invalid JSON"
fi
out=$("$ENTRY" redis bigkeys --limit 10 --top 2 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis bigkeys --limit 10 --top 2
assert_contains "$out" "user:1" "bigkeys includes largest key"
assert_contains "$out" "100" "bigkeys shows size"
out=$("$ENTRY" redis bigkeys --limit 10 --top 2 --json 2>/dev/null)
assert_contains "$out" '"type":"string"' "bigkeys json type"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "bigkeys --json invalid JSON"
fi
out=$("$ENTRY" redis ttl --limit 10 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis ttl --limit 10
assert_contains "$out" "lt_1h" "ttl buckets header"
out=$("$ENTRY" redis ttl --limit 10 --json 2>/dev/null)
assert_contains "$out" '"lt_1h":1' "ttl json lt_1h"
assert_contains "$out" '"no_ttl":1' "ttl json no_ttl"
out=$("$ENTRY" redis prefix --limit 10 --top 5 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis prefix --limit 10 --top 5
assert_contains "$out" "user" "prefix output includes user"
out=$("$ENTRY" redis prefix --limit 10 --top 5 --json 2>/dev/null)
assert_contains "$out" '"prefix":"user"' "prefix json user"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "prefix --json invalid JSON"
fi

# CASE: backup create/list/verify
BK_DIR="$TEST_TMP_ROOT/backups"
FILE=$("$ENTRY" backup create -i demo -o "$BK_DIR" --tag t1 2>/dev/null) || true
[ -n "$FILE" ] || _fail "backup create returned no path"
[ -f "$FILE" ] || _fail "backup file missing: $FILE"
[ -f "$FILE.manifest" ] || _fail "backup manifest missing: $FILE.manifest"
assert_exit_code 0 "$ENTRY" backup verify "$FILE"
out=$("$ENTRY" backup list -o "$BK_DIR" 2>/dev/null)
assert_exit_code 0 "$ENTRY" backup list -o "$BK_DIR"
assert_contains "$out" "demo" "backup list shows instance"
assert_contains "$out" "t1" "backup list shows tag"

# CASE: RDB 导出失败必须非 0（曾被 rm -f 覆盖成 0）且不留下半成品
_FAIL_DIR="$TEST_TMP_ROOT/backups-fail"
rc=0
MOCK_RDB_FAIL=1 "$ENTRY" backup create -i demo -o "$_FAIL_DIR" >"$TEST_TMP_ROOT/rdb-fail.out" 2>"$TEST_TMP_ROOT/rdb-fail.err" || rc=$?
assert_eq "4" "$rc" "backup create returns 4 when RDB export fails"
assert_not_contains "$(cat "$TEST_TMP_ROOT/rdb-fail.out")" "备份完成" "failed backup must not print success"
assert_false test -e "$_FAIL_DIR"/demo-*.rdb

# CASE: restore 演练 / apply
out=$("$ENTRY" restore "$FILE" 2>/dev/null)
assert_exit_code 0 "$ENTRY" restore "$FILE"
assert_contains "$out" "停止目标 Redis" "restore dry-run prints plan"
DEST="$TEST_TMP_ROOT/redis-data"
mkdir -p "$DEST"
assert_exit_code 3 "$ENTRY" restore "$FILE" --dest "$DEST" --apply
assert_exit_code 0 "$ENTRY" restore "$FILE" --dest "$DEST" --apply --yes
[ -f "$DEST/dump.rdb" ] || _fail "restore apply did not write dump.rdb"
cmp -s "$FILE" "$DEST/dump.rdb" || _fail "restored file content differs"

# CASE: tamper detection -> SK_VERIFY(5)
printf 'tampered\n' >> "$FILE"
assert_exit_code 5 "$ENTRY" backup verify "$FILE"
assert_exit_code 5 "$ENTRY" restore "$FILE" --dest "$DEST" --apply --yes
