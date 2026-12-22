#!/usr/bin/env bash
# Redis 只读基础层测试：用 mock redis-cli，不依赖真实 Redis 服务。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

ENTRY="$TEST_ROOT/bin/redistoolbox"
export HOME="$TEST_TMP_ROOT/home-redis-read"
mkdir -p "$HOME" "$TEST_TMP_ROOT/mockbin-redis-read"
MOCK_LOG="$TEST_TMP_ROOT/redis-cli.log"
export MOCK_LOG
CRED="$TEST_TMP_ROOT/redis-read.pass"
printf 'S3CRETPASS\n' > "$CRED"
chmod 600 "$CRED"

cat > "$TEST_TMP_ROOT/mockbin-redis-read/redis-cli" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$MOCK_LOG"
printf 'auth=%s\n' "${REDISCLI_AUTH:+set}" >> "$MOCK_LOG"
port="6379"
while [ $# -gt 0 ]; do
  case "$1" in
    -h|-p|-n|--user|--cacert|--cert|--key)
      if [ "$1" = "-p" ]; then port="$2"; fi
      shift 2
      ;;
    --no-auth-warning|--no-raw|--tls) shift ;;
    *) break ;;
  esac
done
cmd="${1:-}"
if [ "${MOCK_SLEEP:-0}" = "1" ]; then exec sleep 5; fi
case "$cmd" in
  INFO)
    section="${2:-}"
    if [ -z "$section" ]; then
      printf '# Server\r\nredis_version:7.2.4\r\nredis_mode:standalone\r\n# Clients\r\nconnected_clients:3\r\n'
      exit 0
    fi
    case "$section" in
      server) printf '# Server\r\nredis_version:7.2.4\r\nredis_mode:standalone\r\ntcp_port:6379\r\n' ;;
      memory) printf '# Memory\r\nused_memory:1048576\r\nused_memory_human:1.00M\r\nused_memory_rss:2097152\r\nmaxmemory:4194304\r\nmaxmemory_policy:allkeys-lru\r\nmem_fragmentation_ratio:2.00\r\n' ;;
      keyspace) printf '# Keyspace\r\ndb0:keys=123,expires=4,avg_ttl=1500\r\ndb1:keys=5,expires=0,avg_ttl=0\r\n' ;;
      replication)
        if [ "$port" = "6380" ]; then
          printf '# Replication\r\nrole:slave\r\nmaster_host:10.0.0.1\r\nmaster_port:6379\r\nmaster_link_status:up\r\nmaster_last_io_seconds_ago:1\r\nslave_repl_offset:999\r\n'
        else
          printf '# Replication\r\nrole:master\r\nconnected_slaves:1\r\nslave0:ip=10.0.0.2,port=6379,state=online,offset=500,lag=0\r\nmaster_replid:abc123\r\nmaster_repl_offset:500\r\n'
        fi
        ;;
      *) printf '# Server\r\nredis_version:7.2.4\r\n' ;;
    esac
    ;;
  SLOWLOG)
    if [ "${2:-}" = "LEN" ]; then
      printf '2\n'
    else
      cat <<'OUT'
1) 1) (integer) 7
   2) (integer) 1700000000
   3) (integer) 1234
   4) 1) "SET"
      2) "secret-key"
      3) "secret-value"
   5) "127.0.0.1:40000"
   6) ""
2) 1) (integer) 6
   2) (integer) 1700000001
   3) (integer) 999
   4) 1) "GET"
      2) "secret-key"
   5) "127.0.0.1:40001"
   6) ""
OUT
    fi
    ;;
  *) printf 'ERR unknown command\n'; exit 1 ;;
esac
SH
chmod +x "$TEST_TMP_ROOT/mockbin-redis-read/redis-cli"
export PATH="$TEST_TMP_ROOT/mockbin-redis-read:$PATH"

assert_exit_code 0 "$ENTRY" instance add demo --host 127.0.0.1 --port 6379 --user monitor --credential-file "$CRED"
assert_exit_code 0 "$ENTRY" instance add replica --host 127.0.0.1 --port 6380 --user monitor --credential-file "$CRED"
assert_exit_code 0 "$ENTRY" instance use demo

# CASE: info 输出与 JSON
out=$("$ENTRY" redis info 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis info
assert_contains "$out" "redis_version:7.2.4" "info includes redis_version"
assert_contains "$out" "connected_clients:3" "info includes clients section"
out=$("$ENTRY" redis info server 2>/dev/null)
assert_contains "$out" "redis_mode:standalone" "info server section"
out=$("$ENTRY" redis info --json 2>/dev/null)
assert_contains "$out" '"server"' "info json has server section"
assert_contains "$out" '"redis_version":"7.2.4"' "info json has redis_version"
assert_not_contains "$out" "[INFO]" "json stdout has no logs"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "info --json invalid JSON"
fi
assert_exit_code 2 "$ENTRY" redis info no-such-section

# CASE: memory
out=$("$ENTRY" redis memory 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis memory
assert_contains "$out" "used_memory: 1048576" "memory human output"
assert_contains "$out" "maxmemory_policy: allkeys-lru" "memory policy"
out=$("$ENTRY" redis memory --json 2>/dev/null)
assert_contains "$out" '"used_memory":"1048576"' "memory json used_memory"
assert_contains "$out" '"maxmemory_policy":"allkeys-lru"' "memory json policy"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "memory --json invalid JSON"
fi

# CASE: keyspace
out=$("$ENTRY" redis keyspace 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis keyspace
assert_contains "$out" "DB" "keyspace table header"
assert_contains "$out" "db0" "keyspace db0"
assert_contains "$out" "123" "keyspace keys count"
assert_contains "$out" "1500" "keyspace avg ttl"
out=$("$ENTRY" redis keyspace --json 2>/dev/null)
assert_contains "$out" '"databases"' "keyspace json"
assert_contains "$out" '"db":"db0"' "keyspace json db0"
assert_contains "$out" '"keys":123' "keyspace json keys numeric"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "keyspace --json invalid JSON"
fi

# CASE: replication master/slave
out=$("$ENTRY" redis replication 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis replication
assert_contains "$out" "role: master" "replication role master"
assert_contains "$out" "slave0: ip=10.0.0.2" "replication slave0"
out=$("$ENTRY" redis replication --json 2>/dev/null)
assert_contains "$out" '"slave0"' "replication json slave0"
assert_contains "$out" '"state":"online"' "replication json state"
assert_contains "$out" '"role":"master"' "replication json role"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "replication --json invalid JSON"
fi
out=$("$ENTRY" redis replication -i replica 2>/dev/null)
assert_contains "$out" "role: slave" "replication slave role"
assert_contains "$out" "master_link_status: up" "replication link status"

# CASE: slowlog redaction + json + limit
out=$("$ENTRY" redis slowlog 2>/dev/null)
assert_exit_code 0 "$ENTRY" redis slowlog
assert_contains "$out" "SET" "slowlog shows command"
assert_contains "$out" "<redacted>" "slowlog redacts args"
assert_not_contains "$out" "secret-key" "slowlog must not leak key"
assert_not_contains "$out" "secret-value" "slowlog must not leak value"
out=$("$ENTRY" redis slowlog --json 2>/dev/null)
assert_contains "$out" '"entries"' "slowlog json entries"
assert_contains "$out" '"command":"SET"' "slowlog json command"
assert_contains "$out" '"args_redacted":true' "slowlog json redacted flag"
assert_not_contains "$out" "secret-key" "slowlog json must not leak key"
if command -v python3 >/dev/null 2>&1; then
  printf '%s' "$out" | python3 -c 'import json,sys; json.load(sys.stdin)' || _fail "slowlog --json invalid JSON"
fi
assert_exit_code 2 "$ENTRY" redis slowlog --limit abc
assert_exit_code 2 "$ENTRY" redis slowlog --limit 0

# CASE: redis_exec 连接参数与认证不进入命令行
if grep -q -- "-h 127.0.0.1 -p 6379 -n 0 --user monitor --no-auth-warning INFO" "$MOCK_LOG"; then :; else
  sed -n '1,20p' "$MOCK_LOG" >&2
  _fail "redis_exec connection args missing"
fi
grep -q '^auth=set$' "$MOCK_LOG" || _fail "REDISCLI_AUTH was not set"
if grep -q 'S3CRETPASS' "$MOCK_LOG"; then _fail "password leaked into argv/log"; fi

# CASE: 错误路径与超时
assert_exit_code 2 "$ENTRY" redis nonsense
assert_exit_code 3 "$ENTRY" redis info -i no-such-instance
if command -v perl >/dev/null 2>&1; then
  rc=0
  MOCK_SLEEP=1 "$ENTRY" redis info -i demo --timeout 1 >/dev/null 2>"$TEST_TMP_ROOT/timeout.err" || rc=$?
  assert_eq "4" "$rc" "timeout returns SK_NET(4)"
  assert_contains "$(cat "$TEST_TMP_ROOT/timeout.err" 2>/dev/null)" "超时" "timeout logs error"
fi
