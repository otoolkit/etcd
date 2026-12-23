#!/usr/bin/env bash
#
# endpoint 子命令：etcd 端点/成员/告警/leader 查询（只读）。

cmd_endpoint() {
  local __inst="" __endpoints="" __cacert="" __cert="" __key="" __action=""

  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __endpoints --endpoints 1
  cli_opt __cacert --cacert 1
  cli_opt __cert --cert 1
  cli_opt __key --key 1
  cli_opts "$@" || return $?

  app_conf_load || return $?

  __action=${SK_OPTS_LEFT[0]:-}
  case "$__action" in
    health | status | members | db-size | alarms | leader | raft) ;;
    *)
      if [ -z "$__action" ]; then
        log_error "用法: etcdtoolbox endpoint <health|status|members|db-size|alarms|leader|raft> [-i INSTANCE]"
      else
        etcd_suggest_action "$__action" health status members db-size alarms leader raft
      fi
      return "$SK_USAGE"
      ;;
  esac

  etcd_cli_conn_build "$__inst" "$__endpoints" "$__cacert" "$__cert" "$__key" || return $?

  case "$__action" in
    health) etcd_endpoint_health ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
    status) etcd_endpoint_status ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
    members) etcd_member_list ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
    db-size) etcd_db_size ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
    alarms) etcd_alarm_list ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
    leader) etcd_leader ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
    raft) etcd_raft_status ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} ;;
  esac
  return $?
}

ettb_cmd endpoint "etcd 端点/成员/告警/leader 查询（health/status/members/db-size/alarms/leader/raft）" \
  "endpoint <health|status|members|db-size|alarms|leader|raft> [-i INSTANCE] [--endpoints URL] [--cacert FILE] [--cert FILE] [--key FILE]" \
  --group "巡检与诊断" --requires "etcdctl" --risk low
