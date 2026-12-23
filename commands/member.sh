#!/usr/bin/env bash
#
# member 子命令：etcd 成员管理（list | add | remove）。
# add/remove 默认演练，显式 --apply 才执行。

cmd_member() {
  local __inst="" __endpoints="" __cacert="" __cert="" __key=""
  local __peer_urls="" __apply="" __action="" __name="" __id=""

  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __endpoints --endpoints 1
  cli_opt __cacert --cacert 1
  cli_opt __cert --cert 1
  cli_opt __key --key 1
  cli_opt __peer_urls --peer-urls 1
  cli_opt __apply --apply -a
  cli_opts "$@" || return $?

  app_conf_load || return $?

  __action=${SK_OPTS_LEFT[0]:-list}
  case "$__action" in
    list | add | remove) ;;
    *)
      if [ -z "$__action" ]; then
        log_error "用法: etcdtoolbox member <list|add NAME --peer-urls URLS|remove ID> [--apply] [-i INSTANCE]"
      else
        etcd_suggest_action "$__action" list add remove
      fi
      return "$SK_USAGE"
      ;;
  esac

  etcd_cli_conn_build "$__inst" "$__endpoints" "$__cacert" "$__cert" "$__key" || return $?

  case "$__action" in
    list)
      etcd_member_list ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"}
      return $?
      ;;
    add)
      __name=${SK_OPTS_LEFT[1]:-}
      if [ -z "$__name" ]; then
        log_error "用法: etcdtoolbox member add NAME --peer-urls URLS [--apply]"
        return "$SK_USAGE"
      fi
      if [ -z "$__peer_urls" ]; then
        log_error "缺少 --peer-urls URLS"
        return "$SK_USAGE"
      fi
      if [ -z "$__apply" ]; then
        printf 'etcdtoolbox member add %s --peer-urls %s --apply\n' "$__name" "$__peer_urls"
        if [ -n "$__inst" ]; then
          printf '# instance: %s\n' "$__inst"
        fi
        log_warn "演练模式（加 --apply 才执行）"
        return 0
      fi
      etcd_member_add "$__name" "$__peer_urls" ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "成员已加入: $__name"
      ;;
    remove)
      __id=${SK_OPTS_LEFT[1]:-}
      if [ -z "$__id" ]; then
        log_error "用法: etcdtoolbox member remove ID [--apply]"
        return "$SK_USAGE"
      fi
      case "$__id" in
        *[!A-Fa-f0-9]*)
          log_error "member ID 非法: $__id"
          return "$SK_USAGE"
          ;;
      esac
      if [ -z "$__apply" ]; then
        printf 'etcdtoolbox member remove %s --apply\n' "$__id"
        if [ -n "$__inst" ]; then
          printf '# instance: %s\n' "$__inst"
        fi
        log_warn "演练模式（加 --apply 才执行）"
        return 0
      fi
      etcd_member_remove "$__id" ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "成员已移除: $__id"
      ;;
  esac
  return 0
}

ettb_cmd member "etcd 成员管理（list/add/remove）" \
  "member <list|add NAME --peer-urls URLS|remove ID> [--apply] [-i INSTANCE] [--endpoints URL] [--cacert FILE] [--cert FILE] [--key FILE]" \
  --group "成员与端点" --requires "etcdctl" --risk high
