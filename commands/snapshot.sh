#!/usr/bin/env bash
#
# snapshot 子命令：etcd 快照 save | status | verify | restore。
# 只提供引擎层原语；停控制面/切换数据目录等编排由调用方负责。

cmd_snapshot() {
  local __inst="" __endpoints="" __cacert="" __cert="" __key=""
  local __data_dir="" __apply="" __action="" __file=""

  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opt __endpoints --endpoints 1
  cli_opt __cacert --cacert 1
  cli_opt __cert --cert 1
  cli_opt __key --key 1
  cli_opt __data_dir --data-dir 1
  cli_opt __apply --apply -a
  cli_opts "$@" || return $?

  app_conf_load || return $?

  __action=${SK_OPTS_LEFT[0]:-}
  case "$__action" in
    save | status | verify | restore) ;;
    *)
      if [ -z "$__action" ]; then
        log_error "用法: etcdtoolbox snapshot <save|status|verify|restore> ..."
      else
        etcd_suggest_action "$__action" save status verify restore
      fi
      return "$SK_USAGE"
      ;;
  esac

  case "$__action" in
    status)
      _ettb_snapshot_status "${SK_OPTS_LEFT[1]:-}"
      return $?
      ;;
    verify)
      _ettb_snapshot_verify "${SK_OPTS_LEFT[1]:-}"
      return $?
      ;;
    save)
      __file=${SK_OPTS_LEFT[1]:-}
      if [ -z "$__file" ]; then
        log_error "用法: etcdtoolbox snapshot save <file> [连接选项]"
        return "$SK_USAGE"
      fi
      etcd_cli_conn_build "$__inst" "$__endpoints" "$__cacert" "$__cert" "$__key" || return $?
      etcd_snapshot_save "$__file" ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "etcd 快照已保存: $__file"
      ;;
    restore)
      __file=${SK_OPTS_LEFT[1]:-}
      if [ -z "$__file" ]; then
        log_error "用法: etcdtoolbox snapshot restore <file> --data-dir <dir> [--apply]"
        return "$SK_USAGE"
      fi
      if [ -z "$__data_dir" ]; then
        log_error "缺少 --data-dir <恢复目标目录>"
        return "$SK_USAGE"
      fi
      if [ -z "$__apply" ]; then
        printf 'etcdtoolbox snapshot restore %s --data-dir %s --apply\n' "$__file" "$__data_dir"
        if [ -n "$__inst" ]; then
          printf '# instance: %s\n' "$__inst"
        fi
        log_warn "演练模式（加 --apply 才执行）"
        return 0
      fi
      etcd_cli_conn_build "$__inst" "$__endpoints" "$__cacert" "$__cert" "$__key" || return $?
      etcd_snapshot_restore "$__file" "$__data_dir" ${_ETCD_CLI_CONN_ARGS[@]+"${_ETCD_CLI_CONN_ARGS[@]}"} || return $?
      log_ok "快照已恢复到 $__data_dir"
      ;;
  esac
  return 0
}

_ettb_snapshot_status() {
  local __file=${1:-}
  if [ -z "$__file" ]; then
    log_error "用法: etcdtoolbox snapshot status <file>"
    return "$SK_USAGE"
  fi
  etcd_snapshot_status "$__file"
}

_ettb_snapshot_verify() {
  local __file=${1:-} __rc=0
  if [ -z "$__file" ]; then
    log_error "用法: etcdtoolbox snapshot verify <file>"
    return "$SK_USAGE"
  fi
  etcd_snapshot_verify "$__file" || __rc=$?
  if [ "$__rc" -eq 0 ]; then
    log_ok "快照校验通过: $__file"
    return 0
  fi
  if [ "$__rc" -eq "$SK_PRECOND" ]; then
    log_error "缺少 etcd 客户端: $(etcd_client_bin)"
  else
    log_error "快照校验失败: $__file"
  fi
  return "$__rc"
}

ettb_cmd snapshot "etcd 快照管理（save/status/verify/restore）" \
  "snapshot <save FILE|status FILE|verify FILE|restore FILE --data-dir DIR [--apply]> [-i INSTANCE] [--endpoints URL] [--cacert FILE] [--cert FILE] [--key FILE]" \
  --group "备份与恢复" --requires "etcdctl" --risk high
