#!/usr/bin/env bash
#
# info 子命令：输出版本、客户端与当前连接 profile 概况（只读）。

cmd_info() {
  local __inst="" __ver="" __sk="" __file="" __root=""
  cli_opt_init
  cli_opt __inst --instance -i 1
  cli_opts "$@" || return $?
  app_conf_load || return $?
  [ -n "$__inst" ] || __inst=$(etcd_instance_current 2>/dev/null || true)
  __root=${ETTB_ROOT:-$APP_ROOT}
  __ver=$(tr -d '[:space:]' <"$__root/VERSION" 2>/dev/null || printf 'dev')
  __sk=$(tr -d '[:space:]' <"${SHELLKIT_ROOT:-$__root/vendor/shellkit}/VERSION" 2>/dev/null || printf 'dev')
  printf 'toolbox: %s\n' "etcdtoolbox"
  printf 'version: %s (api v%s, shellkit %s)\n' "$__ver" "$ETTB_API_VERSION" "$__sk"
  printf 'host: %s\n' "$(etcd_distro 2>/dev/null || printf '?')"
  etcd_client_info 2>/dev/null || true
  if [ -n "$__inst" ]; then
    __file=$(etcd_instance_file "$__inst") || { log_error "实例名非法: $__inst"; return "$SK_USAGE"; }
    [ -r "$__file" ] || { log_error "实例不存在: $__inst"; return "$SK_PRECOND"; }
    printf 'instance: %s\n' "$__inst"
    printf 'profile: %s\n' "$__file"
    printf '  endpoints: %s\n' "$(etcd_profile_get "$__file" ETTB_ENDPOINTS "")"
    printf '  cacert: %s\n' "$(etcd_profile_get "$__file" ETTB_CACERT "")"
    printf '  cert: %s\n' "$(etcd_profile_get "$__file" ETTB_CERT "")"
    printf '  key: %s\n' "$(etcd_profile_get "$__file" ETTB_KEY "")"
    printf '  env: %s\n' "$(etcd_profile_get "$__file" ETTB_ENV "")"
    printf '  tags: %s\n' "$(etcd_profile_get "$__file" ETTB_TAGS "")"
  else
    printf 'instance: (none)\n'
    printf 'endpoints (default): %s\n' "$(etcd_conf ETTB_ENDPOINTS "https://127.0.0.1:2379")"
  fi
  return 0
}

ettb_cmd info "输出工具箱与连接 profile 概况" "info [-i INSTANCE]" \
  --group "巡检与诊断" --risk low
