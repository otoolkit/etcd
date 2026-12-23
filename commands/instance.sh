#!/usr/bin/env bash
#
# instance 子命令：etcd 连接 profile 管理（KEY=VALUE；不 source）。

cmd_instance() {
  local __act=""
  cli_opt_init
  cli_opt __inst_env --env 1
  cli_opt __inst_endpoints --endpoints 1
  cli_opt __inst_cacert --cacert 1
  cli_opt __inst_cert --cert 1
  cli_opt __inst_key --key 1
  cli_opt __inst_tags --tags 1
  cli_opt __inst_yes --yes -y
  cli_opt __inst_force --force -f
  cli_opts "$@" || return $?
  __act=${SK_OPTS_LEFT[0]:-list}
  case "$__act" in
    list) _ettb_inst_list ;;
    path) etcd_instance_dir ;;
    show) _ettb_inst_show "${SK_OPTS_LEFT[1]:-}" ;;
    add) _ettb_inst_add "${SK_OPTS_LEFT[1]:-}" ;;
    use) _ettb_inst_use "${SK_OPTS_LEFT[1]:-}" ;;
    current) _ettb_inst_current ;;
    remove) _ettb_inst_remove "${SK_OPTS_LEFT[1]:-}" ;;
    validate) _ettb_inst_validate "${SK_OPTS_LEFT[1]:-}" ;;
    *)
      etcd_suggest_action "$__act" list path show add use current remove validate
      return "$SK_USAGE"
      ;;
  esac
  return $?
}

_ettb_inst_list() {
  local __d="" __c="" __f="" __n=""
  __d=$(etcd_instance_dir) || return $?
  __c=$(etcd_instance_current 2>/dev/null || true)
  printf '%-20s %s\n' NAME STATUS
  if [ -d "$__d" ]; then
    for __f in "$__d"/*.conf; do
      [ -e "$__f" ] || continue
      __n=$(basename "$__f" .conf)
      if [ "$__n" = "$__c" ]; then
        printf '%-20s %s\n' "$__n" "current"
      else
        printf '%-20s %s\n' "$__n" ""
      fi
    done
  fi
  return 0
}

_ettb_inst_show() {
  local __n=${1:-} __f=""
  [ -n "$__n" ] || { log_error "用法: etcdtoolbox instance show NAME"; return "$SK_USAGE"; }
  __f=$(etcd_instance_file "$__n") || { log_error "实例名非法: $__n"; return "$SK_USAGE"; }
  [ -r "$__f" ] || { log_error "实例不存在: $__n"; return "$SK_PRECOND"; }
  cat "$__f"
  return 0
}

_ettb_inst_add() {
  local __name=${1:-} __dir="" __file="" __content=""
  [ -n "$__name" ] || { log_error "用法: etcdtoolbox instance add NAME [选项]"; return "$SK_USAGE"; }
  etcd_instance_valid_name "$__name" || { log_error "实例名非法: $__name"; return "$SK_USAGE"; }
  __dir=$(etcd_instance_dir) || return $?
  __file=$(etcd_instance_file "$__name") || { log_error "实例名非法: $__name"; return "$SK_USAGE"; }
  if [ -e "$__file" ] && [ "${__inst_force:-}" != "1" ]; then
    log_error "实例已存在: ${__name}（加 --force 覆盖）"
    return "$SK_PRECOND"
  fi

  local __v_env="${__inst_env:-}"
  local __v_endpoints="${__inst_endpoints:-https://127.0.0.1:2379}"
  local __v_cacert="${__inst_cacert:-}"
  local __v_cert="${__inst_cert:-}"
  local __v_key="${__inst_key:-}"
  local __v_tags="${__inst_tags:-}"

  if [ -n "$__v_env" ]; then etcd_validated validate_single_line "$__v_env" || return $?; fi
  if [ -n "$__v_endpoints" ]; then etcd_validated validate_single_line "$__v_endpoints" || return $?; fi
  if [ -n "$__v_cacert" ]; then etcd_validated validate_single_line "$__v_cacert" || return $?; fi
  if [ -n "$__v_cert" ]; then etcd_validated validate_single_line "$__v_cert" || return $?; fi
  if [ -n "$__v_key" ]; then etcd_validated validate_single_line "$__v_key" || return $?; fi
  if [ -n "$__v_tags" ]; then etcd_validated validate_single_line "$__v_tags" || return $?; fi
  if [ -z "$__v_endpoints" ]; then
    log_error "ENDPOINTS 不能为空"
    return "$SK_USAGE"
  fi
  if { [ -n "$__v_cert" ] && [ -z "$__v_key" ]; } || { [ -z "$__v_cert" ] && [ -n "$__v_key" ]; }; then
    log_error "证书配置不完整：--cert 与 --key 需同时提供"
    return "$SK_USAGE"
  fi

  fs_ensure_dir "$__dir" 700 || return "$SK_ERR"
  __content=$(printf 'ETTB_ENDPOINTS=%s\nETTB_CACERT=%s\nETTB_CERT=%s\nETTB_KEY=%s\nETTB_ENV=%s\nETTB_TAGS=%s\n' \
    "$__v_endpoints" "$__v_cacert" "$__v_cert" "$__v_key" "$__v_env" "$__v_tags")
  fs_atomic_write "$__file" "$__content" 600 || return "$SK_ERR"
  log_ok "已保存实例配置: $__name"
  printf '%s\n' "$__file"
  return 0
}

_ettb_inst_use() {
  local __n=${1:-} __f="" __d=""
  [ -n "$__n" ] || { log_error "用法: etcdtoolbox instance use NAME"; return "$SK_USAGE"; }
  __f=$(etcd_instance_file "$__n") || { log_error "实例名非法: $__n"; return "$SK_USAGE"; }
  [ -r "$__f" ] || { log_error "实例不存在: $__n"; return "$SK_PRECOND"; }
  __d=$(etcd_instance_dir) || return $?
  fs_atomic_write "$__d/.current" "$__n" 644 || return "$SK_ERR"
  log_ok "已切换当前实例: $__n"
  return 0
}

_ettb_inst_current() {
  local __n=""
  __n=$(etcd_instance_current) || { log_error "未设置当前实例（etcdtoolbox instance use NAME）"; return "$SK_PRECOND"; }
  printf '%s\n' "$__n"
  return 0
}

_ettb_inst_remove() {
  local __n=${1:-} __f="" __d="" __c=""
  [ -n "$__n" ] || { log_error "用法: etcdtoolbox instance remove NAME --yes"; return "$SK_USAGE"; }
  [ "${__inst_yes:-}" = "1" ] || { log_error "危险操作需显式 --yes: instance remove $__n"; return "$SK_PRECOND"; }
  __f=$(etcd_instance_file "$__n") || { log_error "实例名非法: $__n"; return "$SK_USAGE"; }
  [ -r "$__f" ] || { log_error "实例不存在: $__n"; return "$SK_PRECOND"; }
  __d=$(etcd_instance_dir) || return $?
  rm -f "$__f"
  __c=$(etcd_instance_current 2>/dev/null || true)
  if [ "$__c" = "$__n" ]; then rm -f "$__d/.current"; fi
  log_ok "已删除实例配置: $__n"
  return 0
}

_ettb_inst_validate() {
  local __name=${1:-} __file="" __fail=0 __val="" __ca="" __cert="" __key=""
  [ -n "$__name" ] || __name=$(etcd_instance_current 2>/dev/null || true)
  [ -n "$__name" ] || { log_error "未指定实例（instance validate NAME 或先 instance use NAME）"; return "$SK_PRECOND"; }
  __file=$(etcd_instance_file "$__name") || { log_error "实例名非法: $__name"; return "$SK_USAGE"; }
  [ -r "$__file" ] || { log_error "实例不存在: $__name"; return "$SK_PRECOND"; }

  __val=$(etcd_profile_get "$__file" ETTB_ENDPOINTS "")
  if [ -n "$__val" ]; then
    printf '[ OK ] ENDPOINTS 已配置\n'
  else
    printf '[FAIL] 缺少必填项 ENDPOINTS\n'
    __fail=$((__fail + 1))
  fi

  __ca=$(etcd_profile_get "$__file" ETTB_CACERT "")
  __cert=$(etcd_profile_get "$__file" ETTB_CERT "")
  __key=$(etcd_profile_get "$__file" ETTB_KEY "")

  if [ -n "$__ca" ]; then
    if [ -r "$__ca" ]; then printf '[ OK ] CACERT 可读: %s\n' "$__ca"; else printf '[WARN] CACERT 不存在或不可读: %s\n' "$__ca"; fi
  fi
  if [ -n "$__cert" ] || [ -n "$__key" ]; then
    if [ -z "$__cert" ] || [ -z "$__key" ]; then
      printf '[FAIL] CERT 与 KEY 需同时配置\n'
      __fail=$((__fail + 1))
    else
      if [ -r "$__cert" ]; then printf '[ OK ] CERT 可读: %s\n' "$__cert"; else printf '[FAIL] CERT 不可读: %s\n' "$__cert"; __fail=$((__fail + 1)); fi
      if [ -r "$__key" ]; then printf '[ OK ] KEY 可读: %s\n' "$__key"; else printf '[FAIL] KEY 不可读: %s\n' "$__key"; __fail=$((__fail + 1)); fi
    fi
  fi
  if [ "$__fail" -gt 0 ]; then return "$SK_ERR"; fi
  log_ok "实例配置有效: $__name"
  return 0
}

ettb_cmd instance "etcd 连接 profile 管理（list/show/add/use/current/remove/validate）" \
  "instance [list|path|show NAME|add NAME [--endpoints URL] [--cacert FILE] [--cert FILE] [--key FILE]|use NAME|current|remove NAME --yes|validate [NAME]]" \
  --group "实例管理" --risk low
