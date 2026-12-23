#!/usr/bin/env bash
# etcd 领域 API：统一连接参数、快照原语、健康/端点/成员查询（mock etcdctl）。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

BIN_DIR="$TEST_TMP_ROOT/bin"
MOCK_LOG="$TEST_TMP_ROOT/etcdctl.log"
TEST_HOME="$TEST_TMP_ROOT/home"
mkdir -p "$BIN_DIR" "$TEST_HOME"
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
        printf '[{"Endpoint":"https://etcd-1:2379","Status":{"header":{"member_id":111},"leader":111,"raftTerm":5,"raftIndex":100,"raftAppliedIndex":99,"dbSize":2048}},{"Endpoint":"https://etcd-2:2379","Status":{"header":{"member_id":222},"leader":111,"raftTerm":5,"raftIndex":100,"raftAppliedIndex":100,"dbSize":4096}}]\n'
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
  *" alarm list "*)
    printf 'memberID:111 alarm:NOSPACE\n'
    exit 0
    ;;
  *" alarm disarm "*)
    [ "${MOCK_ALARM_FAIL:-0}" = "1" ] && exit 1
    printf 'alarm disarmed\n'
    exit 0
    ;;
  *" member add "*)
    [ "${MOCK_MEMBER_FAIL:-0}" = "1" ] && exit 1
    printf 'Member 333 added to cluster\n'
    exit 0
    ;;
  *" member remove "*)
    [ "${MOCK_MEMBER_FAIL:-0}" = "1" ] && exit 1
    printf 'Member 222 removed from cluster\n'
    exit 0
    ;;
  *" defrag "*)
    [ "${MOCK_DEFRAG_FAIL:-0}" = "1" ] && exit 1
    printf 'Finished defragmenting etcd member[111]\n'
    exit 0
    ;;
  *" compact "*)
    [ "${MOCK_COMPACT_FAIL:-0}" = "1" ] && exit 1
    printf 'compacted revision 100\n'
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

API_EXTRA_ENV=()

api_call() {
  env -u ETTB_ENDPOINTS -u ETTB_CACERT -u ETTB_CERT -u ETTB_KEY -u ETTB_CLIENT \
    PATH="$BIN_DIR:$PATH" HOME="$TEST_HOME" MOCK_LOG="$MOCK_LOG" \
    APP_CONF="$TEST_HOME/no-config" \
    "${API_EXTRA_ENV[@]+"${API_EXTRA_ENV[@]}"}" \
    bash -c '. "$1/lib/bootstrap.sh"; shift; "$@"' _ "$TEST_ROOT" "$@"
}

TMP="$TEST_TMP_ROOT/api"
mkdir -p "$TMP"
CA="$TMP/ca.crt"; CERT="$TMP/client.crt"; KEY="$TMP/client.key"
: >"$CA"; : >"$CERT"; : >"$KEY"
SNAP="$TMP/etcd.snapshot"

# CASE: snapshot save 显式连接参数与证书透传、文件权限
API_EXTRA_ENV=()
: >"$MOCK_LOG"
assert_exit_code 0 api_call etcd_snapshot_save "$SNAP" \
  --endpoints https://etcd-1:2379 --cacert "$CA" --cert "$CERT" --key "$KEY"
assert_true test -s "$SNAP"
assert_file_mode "$SNAP" 600
log=$(cat "$MOCK_LOG")
assert_contains "$log" "API=3" "sets ETCDCTL_API=3"
assert_contains "$log" "--endpoints=https://etcd-1:2379" "passes endpoints"
assert_contains "$log" "--cacert=$CA" "passes cacert"
assert_contains "$log" "--cert=$CERT" "passes client cert"
assert_contains "$log" "--key=$KEY" "passes client key"
assert_contains "$log" "snapshot save $SNAP" "calls snapshot save"

# CASE: 连接证书成对校验；CA-only 可用
assert_exit_code 3 api_call etcd_health --endpoints https://etcd-1:2379 --cert "$CERT"
assert_exit_code 3 api_call etcd_health --endpoints https://etcd-1:2379 --cert "$CERT" --key "$TMP/nope.key"
assert_exit_code 0 api_call etcd_health --endpoints https://etcd-1:2379 --cacert "$CA"

# CASE: 未显式传参数时回落 ETTB_* 配置（不读 K8S_*/ETCD_*）
: >"$MOCK_LOG"
API_EXTRA_ENV=(ETTB_ENDPOINTS=https://from-config:2379 ETCD_ENDPOINTS=https://k8s-only:2379 K8S_CONTEXT=ctx)
assert_exit_code 0 api_call etcd_health
log=$(cat "$MOCK_LOG")
assert_contains "$log" "--endpoints=https://from-config:2379" "falls back to ETTB_ENDPOINTS"
assert_not_contains "$log" "k8s-only" "ignores ETCD_*/K8S_* config"

# CASE: snapshot status / verify
API_EXTRA_ENV=()
out=$(api_call etcd_snapshot_status "$SNAP" 2>/dev/null)
assert_contains "$out" "HASH" "snapshot_status prints data"
assert_exit_code 0 api_call etcd_snapshot_verify "$SNAP"
assert_exit_code 5 api_call etcd_snapshot_verify "$TMP/missing.snap"
API_EXTRA_ENV=(MOCK_STATUS_FAIL=1)
assert_exit_code 5 api_call etcd_snapshot_verify "$SNAP"
assert_exit_code 5 api_call etcd_snapshot_status "$SNAP"
API_EXTRA_ENV=()

# CASE: snapshot restore 只恢复指定 data-dir
DATA="$TMP/restore"
: >"$MOCK_LOG"
assert_exit_code 0 api_call etcd_snapshot_restore "$SNAP" "$DATA" --endpoints https://etcd-1:2379
assert_true test -f "$DATA/member_id"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "snapshot restore $SNAP --data-dir=$DATA" "restores to requested data-dir"
API_EXTRA_ENV=(MOCK_RESTORE_FAIL=1)
assert_exit_code 1 api_call etcd_snapshot_restore "$SNAP" "$TMP/restore-fail"
API_EXTRA_ENV=()
assert_exit_code 3 api_call etcd_snapshot_restore "$TMP/missing" "$TMP/x"

# CASE: endpoint health / health 别名
API_EXTRA_ENV=()
out=$(api_call etcd_health --endpoints https://etcd-1:2379 --cacert "$CA" 2>/dev/null)
assert_contains "$out" "healthy" "etcd_health prints etcdctl output"
API_EXTRA_ENV=(MOCK_HEALTH_FAIL=1)
assert_exit_code 1 api_call etcd_endpoint_health --endpoints https://etcd-1:2379
API_EXTRA_ENV=()

# CASE: endpoint status / member list / db size
out=$(api_call etcd_endpoint_status --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "ENDPOINT" "endpoint_status prints table"
out=$(api_call etcd_member_list --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "etcd-1" "member_list prints members"
out=$(api_call etcd_db_size --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "https://etcd-1:2379	2048" "db_size first endpoint"
assert_contains "$out" "https://etcd-2:2379	4096" "db_size second endpoint"

# CASE: alarms / leader / raft / status json
API_EXTRA_ENV=()
out=$(api_call etcd_alarm_list --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "NOSPACE" "alarm_list prints alarms"
assert_exit_code 0 api_call etcd_alarm_disarm --endpoints https://etcd-1:2379
API_EXTRA_ENV=(MOCK_ALARM_FAIL=1)
assert_exit_code 1 api_call etcd_alarm_disarm --endpoints https://etcd-1:2379
API_EXTRA_ENV=()
out=$(api_call etcd_endpoint_status_json --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" '"Endpoint":"https://etcd-1:2379"' "endpoint_status_json prints raw json"
out=$(api_call etcd_leader --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "leader_id=111" "leader prints leader_id"
assert_contains "$out" "leader_endpoint=https://etcd-1:2379" "leader prints leader_endpoint"
out=$(api_call etcd_raft_status --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "RAFT_APPLIED_INDEX" "raft_status prints header"
assert_contains "$out" "https://etcd-2:2379" "raft_status lists members"

# CASE: member add / remove
: >"$MOCK_LOG"
assert_exit_code 0 api_call etcd_member_add etcd-3 https://10.0.0.3:2380 --endpoints https://etcd-1:2379
log=$(cat "$MOCK_LOG")
assert_contains "$log" "member add etcd-3 --peer-urls=https://10.0.0.3:2380" "member_add passes name and peer urls"
assert_exit_code 2 api_call etcd_member_add etcd-4
API_EXTRA_ENV=(MOCK_MEMBER_FAIL=1)
assert_exit_code 1 api_call etcd_member_add etcd-4 https://10.0.0.4:2380 --endpoints https://etcd-1:2379
API_EXTRA_ENV=()
assert_exit_code 0 api_call etcd_member_remove 222 --endpoints https://etcd-1:2379
assert_exit_code 2 api_call etcd_member_remove zzz
API_EXTRA_ENV=(MOCK_MEMBER_FAIL=1)
assert_exit_code 1 api_call etcd_member_remove 222 --endpoints https://etcd-1:2379
API_EXTRA_ENV=()

# CASE: defrag / compact
: >"$MOCK_LOG"
out=$(api_call etcd_defrag --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "Finished defragmenting" "defrag prints etcdctl output"
log=$(cat "$MOCK_LOG")
assert_contains "$log" " defrag" "defrag invokes etcdctl defrag"
: >"$MOCK_LOG"
out=$(api_call etcd_compact 100 --endpoints https://etcd-1:2379 2>/dev/null)
assert_contains "$out" "compacted revision 100" "compact prints etcdctl output"
log=$(cat "$MOCK_LOG")
assert_contains "$log" " compact 100" "compact passes revision"
assert_exit_code 2 api_call etcd_compact abc --endpoints https://etcd-1:2379
assert_exit_code 2 api_call etcd_compact 0 --endpoints https://etcd-1:2379
API_EXTRA_ENV=(MOCK_COMPACT_FAIL=1)
assert_exit_code 1 api_call etcd_compact 100 --endpoints https://etcd-1:2379
API_EXTRA_ENV=(MOCK_DEFRAG_FAIL=1)
assert_exit_code 1 api_call etcd_defrag --endpoints https://etcd-1:2379
API_EXTRA_ENV=()

# CASE: 缺 etcdctl 返回前置条件错
API_EXTRA_ENV=(ETTB_CLIENT=no-such-etcdctl)
assert_exit_code 3 api_call etcd_health --endpoints https://etcd-1:2379
