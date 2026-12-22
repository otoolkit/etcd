#!/usr/bin/env bash
# 命令功能：离线只读命令、连接 profile 闭环、snapshot/endpoint 行为、JSON 契约。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

ENTRY="$TEST_ROOT/bin/etcdtoolbox"
export HOME="$TEST_TMP_ROOT/home"
mkdir -p "$HOME"

BIN_DIR="$TEST_TMP_ROOT/bin"
MOCK_LOG="$TEST_TMP_ROOT/etcdctl.log"
mkdir -p "$BIN_DIR"
: >"$MOCK_LOG"

cat >"$BIN_DIR/etcdctl" <<'SH'
#!/usr/bin/env bash
printf 'API=%s ARGS=%s\n' "${ETCDCTL_API:-}" "$*" >>"${MOCK_LOG:?}"
case " $* " in
  *" snapshot save "*)
    [ "${MOCK_SAVE_FAIL:-0}" = "1" ] && exit 1
    for __last in "$@"; do :; done
    printf 'SNAPSHOT' >"$__last"
    exit 0
    ;;
  *" snapshot status "*)
    [ "${MOCK_STATUS_FAIL:-0}" = "1" ] && exit 1
    printf 'HASH\tREVISION\tTOTAL-KEYS\tTOTAL-SIZE\nabc\t42\t10\t1024\n'
    exit 0
    ;;
  *" snapshot restore "*)
    [ "${MOCK_RESTORE_FAIL:-0}" = "1" ] && exit 1
    for __a in "$@"; do
      case "$__a" in
        --data-dir=*) __dd=${__a#*=}; mkdir -p "$__dd"; printf 'RESTORED' >"$__dd/member_id" ;;
      esac
    done
    exit 0
    ;;
  *" endpoint health "*)
    if [ "${MOCK_HEALTH_FAIL:-0}" = "1" ]; then
      printf 'https://127.0.0.1:2379 is unhealthy: failed to commit proposal\n' >&2
      exit 1
    fi
    printf 'https://127.0.0.1:2379 is healthy: successfully committed proposal\n'
    exit 0
    ;;
  *" endpoint status "*)
    case " $* " in
      *" -w json "*)
        printf '[{"Endpoint":"https://etcd-1:2379","Status":{"dbSize":2048}},{"Endpoint":"https://etcd-2:2379","Status":{"dbSize":4096}}]\n'
        ;;
      *)
        printf 'ENDPOINT\tID\tVERSION\tDB SIZE\tIS LEADER\nhttps://127.0.0.1:2379\tabc\t3.5.0\t2.0 kB\ttrue\n'
        ;;
    esac
    exit 0
    ;;
  *" member list "*)
    printf 'ID\tSTATUS\tNAME\tPEER ADDRS\tCLIENT ADDRS\nabc\tstarted\tetcd-1\thttps://10.0.0.1:2380\thttps://10.0.0.1:2379\n'
    exit 0
    ;;
  *" --version "* | *" version "*)
    printf 'etcdctl version: 3.5.12\nAPI version: 3.5\n'
    exit 0
    ;;
esac
exit 0
SH
chmod +x "$BIN_DIR/etcdctl"
export PATH="$BIN_DIR:$PATH"
export MOCK_LOG

out=$("$ENTRY" doctor 2>/dev/null)
assert_exit_code 0 "$ENTRY" doctor
assert_contains "$out" "自检汇总" "doctor prints summary"

out=$("$ENTRY" llms 2>/dev/null)
assert_contains "$out" "etcdtoolbox" "llms mentions project"

out=$("$ENTRY" ai commands 2>/dev/null)
assert_contains "$out" "instance" "ai commands has instance"
assert_contains "$out" "snapshot" "ai commands has snapshot"
out=$("$ENTRY" ai recipes 2>/dev/null)
assert_contains "$out" "etcdtoolbox" "ai recipes mentions project"
assert_exit_code 2 "$ENTRY" ai nonsense

out=$("$ENTRY" api 2>/dev/null)
assert_contains "$out" "API" "api prints API version"

out=$("$ENTRY" cheat list 2>/dev/null)
assert_contains "$out" "snapshot" "cheat list has snapshot topic"
out=$("$ENTRY" cheat show snapshot 2>/dev/null)
assert_contains "$out" "snapshot save" "cheat show snapshot has content"
out=$("$ENTRY" cheat show etcd 2>/dev/null)
assert_contains "$out" "endpoint health" "cheat show etcd migrated topic"
assert_exit_code 2 "$ENTRY" cheat show no-such-topic

assert_exit_code 0 "$ENTRY" instance list
assert_exit_code 2 "$ENTRY" instance no-such-action
assert_exit_code 0 "$ENTRY" instance add demo --endpoints https://127.0.0.1:2379
out=$("$ENTRY" instance list 2>/dev/null)
assert_contains "$out" "demo" "instance list shows demo"
out=$("$ENTRY" instance show demo 2>/dev/null)
assert_contains "$out" "ETTB_ENDPOINTS" "instance show prints prefixed keys"
assert_exit_code 0 "$ENTRY" instance validate demo
assert_exit_code 0 "$ENTRY" instance use demo
out=$("$ENTRY" instance current 2>/dev/null)
assert_eq "demo" "$out" "instance current returns demo"
out=$("$ENTRY" info 2>/dev/null)
assert_contains "$out" "etcdtoolbox" "info has toolbox name"
assert_contains "$out" "instance: demo" "info shows current instance"
assert_contains "$out" "endpoints:" "info shows endpoints"

assert_exit_code 2 "$ENTRY" instance add badcert --cert /tmp/only-cert
assert_exit_code 3 "$ENTRY" instance add demo

assert_exit_code 0 "$ENTRY" ping -i demo
assert_exit_code 3 "$ENTRY" ping -i no-such-instance
assert_exit_code 4 env MOCK_HEALTH_FAIL=1 "$ENTRY" ping -i demo

assert_exit_code 0 "$ENTRY" endpoint health -i demo
out=$("$ENTRY" endpoint status -i demo 2>/dev/null)
assert_contains "$out" "ENDPOINT" "endpoint status prints table"
out=$("$ENTRY" endpoint members -i demo 2>/dev/null)
assert_contains "$out" "etcd-1" "endpoint members lists members"
out=$("$ENTRY" endpoint db-size -i demo 2>/dev/null)
assert_contains "$out" "https://etcd-1:2379" "endpoint db-size lists endpoints"
assert_exit_code 2 "$ENTRY" endpoint nonsense

SNAP="$TEST_TMP_ROOT/etcd.snapshot"
assert_exit_code 0 "$ENTRY" snapshot save "$SNAP" -i demo
assert_true test -f "$SNAP"
assert_file_mode "$SNAP" 600
out=$("$ENTRY" snapshot status "$SNAP" 2>/dev/null)
assert_contains "$out" "HASH" "snapshot status prints table"
assert_exit_code 0 "$ENTRY" snapshot verify "$SNAP"
assert_exit_code 5 env MOCK_STATUS_FAIL=1 "$ENTRY" snapshot verify "$SNAP"

DATA="$TEST_TMP_ROOT/restore-dry"
out=$("$ENTRY" snapshot restore "$SNAP" --data-dir "$DATA" 2>/dev/null)
assert_contains "$out" "snapshot restore" "restore dry-run prints command"
assert_false test -e "$DATA"
assert_exit_code 2 "$ENTRY" snapshot restore "$SNAP"
assert_exit_code 2 "$ENTRY" snapshot nonsense

DATA2="$TEST_TMP_ROOT/restore-apply"
assert_exit_code 0 "$ENTRY" snapshot restore "$SNAP" --data-dir "$DATA2" --apply
assert_true test -f "$DATA2/member_id"

out=$("$ENTRY" health --json 2>/dev/null)
assert_contains "$out" '"ok"' "health json has ok"
assert_contains "$out" '"skip"' "health json has skip"
assert_not_contains "$out" "[INFO]" "json stdout must not have logs"
rc=0
"$ENTRY" health >/dev/null 2>&1 || rc=$?
case "$rc" in
  0 | 1) ;;
  *) _fail "health returned $rc (want 0 or 1)" ;;
esac
assert_exit_code 2 "$ENTRY" health no-such-scope

assert_exit_code 3 "$ENTRY" instance remove demo
assert_exit_code 0 "$ENTRY" instance remove demo --yes
assert_exit_code 3 "$ENTRY" instance current
