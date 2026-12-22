#!/usr/bin/env bash
#
# ping 子命令：探测 etcd 端点连通性/健康。

cmd_ping() {
  local __inst="" __endpoints="" __cacert="" __cert="" __key="" __rc=0 __label=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __endpoints --endpoints 1
  cli_opt __cacert --cacert 1
  cli_opt __cert --cert 1
  cli_opt __key --key 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  etcd_cli_conn_build "$__inst" "$__endpoints" "$__cacert" "$__cert" "$__key" || return $?
  if [ -n "$__inst" ]; then
    __label=": $__inst"
  fi
  etcd_endpoint_health ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} >/dev/null 2>&1 || __rc=$?
  if [ "$__rc" -eq 0 ]; then
    log_ok "etcd 连接正常${__label}"
    return 0
  fi
  if [ "$__rc" -eq "$SK_PRECOND" ]; then
    log_error "etcd 连接前置条件不满足${__label}"
    return "$SK_PRECOND"
  fi
  log_error "etcd 连接失败${__label}"
  return "$SK_NET"
}

ettb_cmd ping "探测 etcd 端点连通性/健康" "ping [-i INSTANCE] [--endpoints URL] [--cacert FILE] [--cert FILE] [--key FILE]" \
  --group "巡检与诊断" --risk low
