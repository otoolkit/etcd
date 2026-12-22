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
