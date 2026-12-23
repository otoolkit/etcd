#!/usr/bin/env bash
#
# maintenance 子命令：etcd 维护操作（defrag | compact | alarm-disarm）。
# 默认演练，显式 --apply 才执行。

cmd_maintenance() {
  local __inst="" __endpoints="" __cacert="" __cert="" __key=""
  local __apply="" __action="" __rev=""

  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __endpoints --endpoints 1
  cli_opt __cacert --cacert 1
  cli_opt __cert --cert 1
  cli_opt __key --key 1
  cli_opt __apply --apply -a
  cli_opts "$@" || return $?

  app_conf_load || return $?

  __action=${SK_OPTS_LEFT[0]:-}
  case "$__action" in
    defrag | compact | alarm-disarm) ;;
    *)
      if [ -z "$__action" ]; then
        log_error "用法: etcdtoolbox maintenance <defrag|compact REVISION|alarm-disarm> [--apply] [-i INSTANCE]"
      else
        etcd_suggest_action "$__action" defrag compact alarm-disarm
      fi
      return "$SK_USAGE"
      ;;
  esac

  if [ "$__action" = "compact" ]; then
    __rev=${SK_OPTS_LEFT[1]:-}
    case "$__rev" in
      '' | *[!0-9]*)
        log_error "revision 必须为正整数: ${__rev:-（空）}"
        return "$SK_USAGE"
        ;;
    esac
    if [ "$__rev" -le 0 ]; then
      log_error "revision 必须大于 0: $__rev"
      return "$SK_USAGE"
    fi
  fi

  etcd_cli_conn_build "$__inst" "$__endpoints" "$__cacert" "$__cert" "$__key" || return $?

  if [ -z "$__apply" ]; then
    case "$__action" in
      defrag) printf 'etcdtoolbox maintenance defrag --apply\n' ;;
      compact) printf 'etcdtoolbox maintenance compact %s --apply\n' "$__rev" ;;
      alarm-disarm) printf 'etcdtoolbox maintenance alarm-disarm --apply\n' ;;
    esac
    if [ -n "$__inst" ]; then
      printf '# instance: %s\n' "$__inst"
    fi
    log_warn "演练模式（加 --apply 才执行）"
    return 0
  fi

  case "$__action" in
    defrag)
      etcd_defrag ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "defrag 完成"
      ;;
    compact)
      etcd_compact "$__rev" ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "compact 完成: revision=$__rev"
      ;;
    alarm-disarm)
      etcd_alarm_disarm ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "alarm disarm 完成"
      ;;
  esac
  return 0
}

ettb_cmd maintenance "etcd 维护操作（defrag/compact/alarm-disarm）" \
  "maintenance <defrag|compact REVISION|alarm-disarm> [--apply] [-i INSTANCE] [--endpoints URL] [--cacert FILE] [--cert FILE] [--key FILE]" \
  --group "维护操作" --requires "etcdctl" --risk high
