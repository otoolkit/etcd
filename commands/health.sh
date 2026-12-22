#!/usr/bin/env bash
#
# health 子命令：工具箱基础健康巡检（--json 输出单行 JSON 汇总）。
# 注意：这是工具箱环境自检；etcd 端点健康请用 endpoint health / ping。

cmd_health() {
  local __json=0 __scope="" __rc=0 __h_dir="" __h_count=0 __h_log=""
  cli_opt_init
  cli_opt __json --json
  cli_opts "$@" || return $?
  app_conf_load || return $?
  __scope=${SK_OPTS_LEFT[0]:-all}
  case "$__scope" in all | config | instance | runtime) ;; *) etcd_suggest_action "$__scope" all config instance runtime; return "$SK_USAGE" ;; esac
  if [ "$__json" = "1" ]; then ETTB_CHECK_QUIET=1; export ETTB_CHECK_QUIET; fi
  etcd_check_begin "etcdtoolbox 健康巡检"
  if [ -n "${SHELLKIT_ROOT:-}" ] && [ -r "$SHELLKIT_ROOT/lib/bootstrap.sh" ]; then etcd_check_ok "shellkit 已加载: ${SHELLKIT_ROOT}"; else etcd_check_fail "shellkit 未加载"; fi
  if [ -f "$APP_ROOT/VERSION" ]; then etcd_check_ok "工程版本文件存在: $(tr -d '[:space:]' <"$APP_ROOT/VERSION" 2>/dev/null || printf '?')"; else etcd_check_fail "缺少 VERSION 文件"; fi
  __h_dir=$(etcd_instance_dir) || __h_dir=""
  if [ -d "$__h_dir" ]; then __h_count=$(find "$__h_dir" -maxdepth 1 -name '*.conf' 2>/dev/null | etcd_count_lines); fi
  if [ "$__h_count" -gt 0 ]; then etcd_check_ok "已注册连接 profile: ${__h_count} 个"; else etcd_check_skip "尚未注册 profile（etcdtoolbox instance add NAME）"; fi
  if etcd_client_available; then etcd_check_ok "etcd 客户端可用: $(etcd_client_bin 2>/dev/null || printf '?')"; else etcd_check_skip "未安装 etcdctl（相关功能跳过）"; fi
  __h_log=$(etcd_conf ETTB_LOG_DIR "${HOME}/.local/share/etcdtoolbox/logs")
  if [ -d "$__h_log" ] && [ -w "$__h_log" ]; then etcd_check_ok "日志目录可写: $__h_log"; else etcd_check_warn "日志目录不可写: $__h_log"; fi
  etcd_check_end || __rc=$?
  if [ "$__json" = "1" ]; then etcd_check_summary_json; fi
  unset ETTB_CHECK_QUIET
  return "$__rc"
}

ettb_cmd health "工具箱健康巡检（--json 单行汇总）" "health [all|config|instance|runtime] [--json]" \
  --group "巡检与诊断" --risk low
