#!/usr/bin/env bash
# 基础层：只 source bootstrap.sh 就能拿到领域 API 与注册表 API。
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_helper.sh"

out=$(bash -c 'set -eu; . "$1/lib/bootstrap.sh"; declare -F etcd_conf >/dev/null; declare -F ettb_cmd >/dev/null; declare -F etcd_snapshot_save >/dev/null; declare -F etcd_snapshot_restore >/dev/null; declare -F etcd_snapshot_verify >/dev/null; declare -F etcd_health >/dev/null; declare -F etcd_endpoint_status >/dev/null; declare -F etcd_member_list >/dev/null; declare -F etcd_db_size >/dev/null; declare -F etcd_instance_file >/dev/null; printf ok' _ "$TEST_ROOT" 2>/dev/null)
assert_eq "ok" "$out" "bootstrap exposes etcd_* and ettb_* APIs"

out=$(env -u ETTB_LOG_DIR bash -c 'set -eu; . "$1/lib/bootstrap.sh"; etcd_conf ETTB_LOG_DIR "fallback"' _ "$TEST_ROOT" 2>/dev/null)
assert_eq "fallback" "$out" "etcd_conf falls back to default"

# CASE: 领域 API 不读取 K8S_* / ETCD_* 配置
out=$(env -u ETTB_ENDPOINTS -u ETTB_CACERT -u ETTB_CERT -u ETTB_KEY ETCD_ENDPOINTS=https://k8s-only:2379 K8S_CONTEXT=ctx bash -c '
  set -eu
  . "$1/lib/bootstrap.sh"
  _etcd_conn_parse
  _etcd_conn_resolve strict >/dev/null 2>&1 || exit 4
  printf "%s\n" "${_ETCD_CONN_ARGS[0]}"
' _ "$TEST_ROOT" 2>/dev/null)
assert_eq "--endpoints=https://127.0.0.1:2379" "$out" "etcd toolbox ignores K8S_*/ETCD_* config"

# CASE: 相对路径输入必须规范化为绝对 SHELLKIT_ROOT（cd 之后仍可读）
rel="$TEST_TMP_ROOT/rels-$$"
mkdir -p "$rel/proj/vendor/shellkit/lib"
: >"$rel/proj/vendor/shellkit/lib/bootstrap.sh"
echo "9.9.9" >"$rel/proj/vendor/shellkit/VERSION"
rc=0
out=$(env -u SHELLKIT_DIR -u SHELLKIT_ROOT -u SHELLKIT_LIB -u SHELLKIT_LOADED -u SK_VERSION \
  bash -c '
    set -u
    cd "'"$rel"'/proj" || exit 2
    . "'"$TEST_ROOT"'/lib/find_shellkit.sh"
    load_shellkit . >/dev/null 2>&1 || exit 3
    printf "ROOT=%s\n" "$SHELLKIT_ROOT"
    cd /
    [ -r "$SHELLKIT_ROOT/VERSION" ] && echo AFTER-CD-OK || echo AFTER-CD-BROKEN
  ') || rc=$?
assert_eq "0" "$rc" "relative BASE load exits 0"
assert_contains "$out" "ROOT=/" "relative BASE yields absolute SHELLKIT_ROOT"
assert_contains "$out" "AFTER-CD-OK" "relative BASE SHELLKIT_ROOT readable after cd"
assert_not_contains "$out" "AFTER-CD-BROKEN" "relative BASE SHELLKIT_ROOT must not break after cd"
