#!/usr/bin/env bash
#
# etcd.sh —— ETCDToolbox 共享层：配置解析、检查记账、系统探测、路径约定。
# 约定（与 shellkit 一致）：
#   - stdout 只给数据；进度与结论说明走 log_*（stderr）
#   - 出参用 printf -v，不直接改调用方变量
#   - Bash 3.2 兼容：禁 declare -A / local -n / mapfile / ${v^^} / [[ -v ]]
#   - 空数组遍历写成 ${arr[@]+"${arr[@]}"}

# ---------- 常量 ----------

# 检查项状态词（人类模式下打印的前缀）
ETTB_ST_OK=" OK "
ETTB_ST_WARN="WARN"
ETTB_ST_FAIL="FAIL"
ETTB_ST_SKIP="SKIP"

# ---------- 配置取值（显式参数 > 环境变量 > 配置文件 > 默认值）----------

# etcd_conf KEY DEFAULT —— 取值并去掉首尾空白
etcd_conf() {
  local __key=${1:-} __default=${2:-} __raw=""
  __raw=$(conf_get_any "$__key" "$__default")
  str_trim __raw
  printf '%s\n' "$__raw"
}

# ---------- 前置检查 ----------

# etcd_need_tools TOOL... —— 缺任何一个返回 SK_PRECOND，列出缺哪些
etcd_need_tools() {
  local __missing="" __t=""
  for __t in "$@"; do
    if ! os_has_cmd "$__t"; then
      __missing="$__missing $__t"
    fi
  done
  if [ -n "$__missing" ]; then
    log_error "缺少工具:${__missing}（离线环境请先安装后重试）"
    return "$SK_PRECOND"
  fi
  return 0
}

# ---------- 系统探测 ----------

# etcd_os —— linux | darwin | other（shellkit os_name 的语义别名，便于记忆）
etcd_os() {
  os_name
}

# ---------- 发行版适配层 ----------
# 支持目标：OpenCloudOS / AliOS(alinux·anolis) / Ubuntu / CentOS / UOS(统信) /
# Kylin(麒麟，服务器与优麒麟桌面) —— 桌面与服务器形态都认。
# os-release 路径可用 ETTB_OS_RELEASE 注入（测试喂 fixture 用）。

# _lin_osr_field KEY —— 从 os-release 取一个字段
_lin_osr_field() {
  # shellkit 的 os_release_field 做同一件事（KEY [FILE]）；ETTB_OS_RELEASE 注入测试 fixture
  os_release_field "${1:-}" "${ETTB_OS_RELEASE:-}"
}

# etcd_distro_id —— 发行版 ID（小写；未知为空）
etcd_distro_id() {
  # shellkit 的 os_distro_id 读同名字段并小写化；文件路径可注入（测试 fixture）
  local __id=""
  __id=$(os_distro_id "${ETTB_OS_RELEASE:-}" 2>/dev/null) || __id=""
  if [ -z "$__id" ]; then
    # 老系统兜底：/etc/*-release 里的特征文件
    if [ -f /etc/redhat-release ]; then
      __id="rhel"
    elif [ -f /etc/debian_version ]; then
      __id="debian"
    fi
  fi
  printf '%s\n' "$__id"
  return 0
}

# etcd_distro_like —— ID_LIKE 原文（小写；可能为空）
etcd_distro_like() {
  local __like=""
  __like=$(_lin_osr_field ID_LIKE 2>/dev/null) || __like=""
  str_lower __like 2>/dev/null || true # 冲保留名时不炸，值保持原样
  printf '%s\n' "$__like"
  return 0
}

# etcd_distro_family —— 家族：debian | rhel | suse | alpine | arch | other
# 判定顺序：强信号 ID 表 → 歧义 ID（kylin/uos/deepin）走 ID_LIKE → ID_LIKE 扫描 → 默认
etcd_distro_family() {
  local __id="" __like=""
  __id=$(etcd_distro_id)
  __like=$(etcd_distro_like)
  case "$__id" in
    debian | ubuntu | raspbian | linuxmint | kali | armbian | elementary | neon | ubuntukylin | deepin | uos)
      printf '%s\n' "debian"
      return 0
      ;;
    centos | rhel | fedora | rocky | almalinux | ol | alinux | alios | alinux3 | anolis | opencloudos | tencentos | tlinux | openeuler | euleros | amzn | oracle)
      printf '%s\n' "rhel"
      return 0
      ;;
    opensuse* | sles | suse)
      printf '%s\n' "suse"
      return 0
      ;;
    alpine)
      printf '%s\n' "alpine"
      return 0
      ;;
    arch | manjaro | endeavouros)
      printf '%s\n' "arch"
      return 0
      ;;
  esac
  # 歧义 ID 与未知 ID：先看 ID_LIKE
  case " $__like " in
    *debian* | *ubuntu*)
      printf '%s\n' "debian"
      return 0
      ;;
    *rhel* | *fedora* | *centos*)
      printf '%s\n' "rhel"
      return 0
      ;;
    *suse*)
      printf '%s\n' "suse"
      return 0
      ;;
  esac
  # 歧义 ID 的默认家族（无 ID_LIKE 时）：麒麟服务器 V10 是 rpm 系
  case "$__id" in
    kylin | kylin-desktop | kylin-server)
      printf '%s\n' "rhel"
      return 0
      ;;
  esac
  printf '%s\n' "other"
  return 0
}

# etcd_distro_variant —— 桌面 | 服务器
# 判定：图形会话环境变量 / 会话定义目录。ETTB_DISTRO_VARIANT 可直接覆盖（测试）。
etcd_distro_variant() {
  if [ -n "${ETTB_DISTRO_VARIANT:-}" ]; then
    printf '%s\n' "$ETTB_DISTRO_VARIANT"
    return 0
  fi
  if [ -n "${XDG_CURRENT_DESKTOP:-}" ] || [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    printf '%s\n' "desktop"
    return 0
  fi
  if [ -d /usr/share/xsessions ] || [ -d /usr/share/wayland-sessions ]; then
    printf '%s\n' "desktop"
    return 0
  fi
  printf '%s\n' "server"
  return 0
}

# etcd_distro —— 发行版标识（读 /etc/os-release；读不到回退 uname）
etcd_distro() {
  local __pretty="" __id=""
  __pretty=$(_lin_osr_field PRETTY_NAME 2>/dev/null) || __pretty=""
  if [ -n "$__pretty" ]; then
    printf '%s\n' "$__pretty"
    return 0
  fi
  __id=$(etcd_distro_id)
  if [ -n "$__id" ]; then
    printf '%s\n' "$__id"
    return 0
  fi
  printf '%s\n' "$(uname -s 2>/dev/null || printf 'unknown')"
  return 0
}

# etcd_svc_manager —— systemd | launchd | none（当前平台可用的服务管理器）
etcd_svc_manager() {
  if [ -n "${SK_SVC_PLATFORM:-}" ]; then
    printf '%s\n' "$SK_SVC_PLATFORM"
    return 0
  fi
  case "$(os_name)" in
    linux)
      if os_has_cmd systemctl && [ -d /run/systemd/system ]; then
        printf '%s\n' "systemd"
      else
        printf '%s\n' "none"
      fi
      ;;
    darwin) printf '%s\n' "launchd" ;;
    *) printf '%s\n' "none" ;;
  esac
  return 0
}

# etcd_is_root —— 当前是否 root（0=是）
# 直接复用 shellkit 的 os_is_root；保留名字是 API 兼容
etcd_is_root() {
  os_is_root
}

# _lin_is_tty —— stdin 是不是终端；测试里可 stub 掉来验证提示路径
_lin_is_tty() {
  [ -t 0 ]
}

# etcd_confirm_danger LABEL [confirmed] —— 危险操作二次确认
# 两步（只在 TTY 下发生）：
#   1. y/N 确认（默认拒绝）—— 若已在交互菜单的风险确认里问过，传 confirmed 跳过
#   2. 逐字输入 LABEL 才放行（回车/输错 = 取消）
# 非交互（管道/cron/CI）直接放行：脚本路径已由 --yes/--force 等显式开关把关；
# 全局 -y（SHELLKIT_NONINTERACTIVE=1）同样跳过，作为预授权逃生口。
# 交互菜单里调用时由 interactive.sh 设 ETTB_INTERACTIVE_CONFIRMED=1，
# 避免「风险确认 + 这里再问一遍 y/N」变成三连问。
# @exitcode 0 放行
# @exitcode 1 用户取消（两步任一没过）
# @stability stable
etcd_confirm_danger() {
  local __label=${1:-} __typed=""
  if [ -z "$__label" ]; then
    return "$SK_USAGE"
  fi
  if ! _lin_is_tty; then
    return 0
  fi
  if [ "${SHELLKIT_NONINTERACTIVE:-0}" = "1" ]; then
    return 0
  fi
  # 第一步：y/N（交互菜单已问过则跳过）
  if [ "${2:-}" != "confirmed" ] && [ "${ETTB_INTERACTIVE_CONFIRMED:-0}" != "1" ]; then
    if ! confirm "危险操作: ${__label} ，确认继续？" n; then
      log_warn "已取消"
      return 1
    fi
  fi
  # 第二步：逐字输入操作名
  if ! ask __typed "二次确认: 请逐字输入「${__label}」（回车取消）" "" ""; then
    log_warn "已取消"
    return 1
  fi
  if [ "$__typed" != "$__label" ]; then
    log_warn "输入不匹配，已取消"
    return 1
  fi
  log_ok "二次确认通过: ${__label}"
  return 0
}

# ---------- 路径与时间 ----------

# ---------- 操作留痕（后台日志） ----------
# 两层日志，互为补充：
#   1. 步骤日志  $ETTB_LOG_DIR/toolbox-YYYYMMDD.log
#      SHELLKIT_LOG_FILE 接管 —— 所有 log_info/warn/error/section 原样落盘，
#      每个操作内部的每一步都留痕（下载、校验、写盘……）。
#   2. 操作审计  $ETTB_LOG_DIR/ops-YYYYMMDD.jsonl
#      每次命令调用一行 JSONL：ts/op/args/rc/sec/user/tty/pid。
#      机器可读，AI 与告警系统都能直接消费。
# 目录：环境变量 ETTB_LOG_DIR > config ETTB_LOG_DIR > ~/.local/share/etcdtoolbox/logs
# 原则：日志失败绝不影响主功能（静默降级，stderr 最多告警一次）。

# etcd_log_init —— 建目录 + 接管 SHELLKIT_LOG_FILE + 顺手清过期日志
# @exitcode 0 就绪（或安静降级）
# @stability stable
etcd_log_init() {
  local __dir="" __keep=""
  __dir=$(etcd_conf ETTB_LOG_DIR "${HOME}/.local/share/etcdtoolbox/logs")
  if ! fs_ensure_dir "$__dir" 700 2>/dev/null; then
    log_warn "日志目录不可写，操作留痕停用: $__dir"
    return 0
  fi
  ETTB_LOG_DIR="$__dir"
  export ETTB_LOG_DIR

  # 步骤日志：日期模板交给 shellkit 1.14 写入时展开（issue #195）——
  # 跨天的长进程自动换文件，入口也不用自己拼日期
  if [ -z "${SHELLKIT_LOG_FILE:-}" ]; then
    SHELLKIT_LOG_FILE="$__dir/toolbox-%Y%m%d.log"
    export SHELLKIT_LOG_FILE
  fi

  # 顺手清理：默认保留 30 天（文件名里的日期比 find -mtime 可靠）
  __keep=$(etcd_conf ETTB_LOG_KEEP_DAYS "30")
  if etcd_is_number "$__keep" && [ "$__keep" -gt 0 ]; then
    find "$__dir" -maxdepth 1 -type f \( -name 'ops-*.jsonl' -o -name 'toolbox-*.log' \) \
      -mtime "+$__keep" -delete 2>/dev/null || true
  fi
  return 0
}

# etcd_op_log OP RC SEC [ARGS_STRING] —— 写一行操作审计（JSONL）
# 调用方：bin 入口（直接执行/交互会话）与 _ettb_dispatch（菜单/REPL 里的每条命令）
# @exitcode 0 总是（写不进就丢，不拦调用方）
# @stability stable
etcd_op_log() {
  local __op=${1:-} __rc=${2:-0} __sec=${3:-0} __args=${4:-}
  local __dir="${ETTB_LOG_DIR:-}" __today __file __rcn=0 __secn=0
  [ -n "$__dir" ] || return 0
  etcd_is_number "$__rc" && __rcn=${__rc}
  etcd_is_number "$__sec" && __secn=${__sec}
  __today=$(date +%Y%m%d)
  __file="$__dir/ops-${__today}.jsonl"
  printf '{"ts":"%s","op":"%s","args":"%s","rc":%s,"sec":%s,"user":"%s","uid":"%s","tty":%s,"pid":%s,"pwd":"%s"}\n' \
    "$(date '+%Y-%m-%dT%H:%M:%S%z')" \
    "$(etcd_json_escape "$__op")" \
    "$(etcd_json_escape "$__args")" \
    "$__rcn" "$__secn" \
    "$(etcd_json_escape "$(id -un 2>/dev/null || printf '?')")" \
    "$(id -u 2>/dev/null || printf '0')" \
    "$([ -t 0 ] && printf true || printf false)" \
    "$$" \
    "$(etcd_json_escape "$PWD")" >>"$__file" 2>/dev/null || true
  return 0
}

# etcd_ts —— 时间戳（备份/收集目录名用）
etcd_ts() {
  date +%Y%m%d%H%M%S
}

# etcd_backup_root OUTVAR —— 备份根目录（默认 ~/.local/share/etcdtoolbox/backups）
etcd_backup_root() {
  local __tgt=${1:-} __d=""
  if [ -z "$__tgt" ]; then
    return "$SK_USAGE"
  fi
  __d=$(etcd_conf ETTB_BACKUP_DIR "${HOME}/.local/share/etcdtoolbox/backups")
  printf -v "$__tgt" '%s' "$__d"
  return 0
}

# etcd_collect_root OUTVAR —— 收集产物根目录（默认 ~/.local/share/etcdtoolbox/collect）
etcd_collect_root() {
  local __tgt=${1:-} __d=""
  if [ -z "$__tgt" ]; then
    return "$SK_USAGE"
  fi
  __d=$(etcd_conf ETTB_COLLECT_DIR "${HOME}/.local/share/etcdtoolbox/collect")
  printf -v "$__tgt" '%s' "$__d"
  return 0
}

# etcd_new_backup_dir OUTVAR [TAG] —— 建一个 <root>/<TAG>-<ts> 并把路径写进 OUTVAR
etcd_new_backup_dir() {
  local __tgt=${1:-} __tag=${2:-backup} __root="" __dir=""
  if [ -z "$__tgt" ]; then
    return "$SK_USAGE"
  fi
  etcd_backup_root __root
  __dir="$__root/$__tag-$(etcd_ts)"
  fs_ensure_dir "$__dir" 700 || return "$SK_ERR"
  printf -v "$__tgt" '%s' "$__dir"
  return 0
}

# ---------- 检查项记账 ----------
# 内部计数器以 ETTB_CHK_ 前缀暴露，仅供 etcd_check_* 自身读写；
# 调用方只用 etcd_check_begin / _ok / _warn / _fail / _skip / _end 这一组。

# _lin_paint LABEL COLOR TEXT —— 按 SK_COLOR_ON 决定带不带 ANSI
_lin_paint() {
  local __label=${1:-} __color=${2:-} __text=${3:-}
  if [ "${SK_COLOR_ON:-0}" = "1" ] && [ -n "$__color" ]; then
    printf '\033[%sm[%s]\033[0m %s' "$__color" "$__label" "$__text"
  else
    printf '[%s] %s' "$__label" "$__text"
  fi
  return 0
}

etcd_check_begin() {
  local __title=${1:-检查}
  ETTB_CHK_OK=0
  ETTB_CHK_WARN=0
  ETTB_CHK_FAIL=0
  ETTB_CHK_SKIP=0
  ETTB_CHK_TITLE="$__title"
  if [ "${ETTB_CHECK_QUIET:-0}" != "1" ]; then
    log_section "$__title"
  fi
  return 0
}

# etcd_check_note STATE TEXT —— 记一条并打印到 stdout（报告本身就是数据）
etcd_check_note() {
  local __state=${1:-} __text=${2:-}
  case "$__state" in
    ok)
      ETTB_CHK_OK=$((${ETTB_CHK_OK:-0} + 1))
      if [ "${ETTB_CHECK_QUIET:-0}" != "1" ]; then _lin_paint "$ETTB_ST_OK" "1;32" "$__text"; printf '\n'; fi
      ;;
    warn)
      ETTB_CHK_WARN=$((${ETTB_CHK_WARN:-0} + 1))
      if [ "${ETTB_CHECK_QUIET:-0}" != "1" ]; then _lin_paint "$ETTB_ST_WARN" "1;33" "$__text"; printf '\n'; fi
      ;;
    fail)
      ETTB_CHK_FAIL=$((${ETTB_CHK_FAIL:-0} + 1))
      if [ "${ETTB_CHECK_QUIET:-0}" != "1" ]; then _lin_paint "$ETTB_ST_FAIL" "1;31" "$__text"; printf '\n'; fi
      ;;
    skip)
      ETTB_CHK_SKIP=$((${ETTB_CHK_SKIP:-0} + 1))
      if [ "${ETTB_CHECK_QUIET:-0}" != "1" ]; then _lin_paint "$ETTB_ST_SKIP" "1;30" "$__text"; printf '\n'; fi
      ;;
    *)
      printf '[????] %s\n' "$__text"
      ;;
  esac
  return 0
}

etcd_check_ok() { etcd_check_note ok "${1:-}"; }
etcd_check_warn() { etcd_check_note warn "${1:-}"; }
etcd_check_fail() { etcd_check_note fail "${1:-}"; }
etcd_check_skip() { etcd_check_note skip "${1:-}"; }

# etcd_check_end —— 打印汇总行；有 FAIL 返回 SK_ERR，只有 WARN 返回 SK_OK
etcd_check_end() {
  local __sum=""
  __sum="----- ${ETTB_CHK_TITLE:-检查} 汇总: ok=${ETTB_CHK_OK:-0} warn=${ETTB_CHK_WARN:-0} fail=${ETTB_CHK_FAIL:-0} skip=${ETTB_CHK_SKIP:-0} -----"
  if [ "${ETTB_CHECK_QUIET:-0}" != "1" ]; then
    if [ "${ETTB_CHK_FAIL:-0}" -gt 0 ] && [ "${SK_COLOR_ON:-0}" = "1" ]; then
      printf '\033[1;31m%s\033[0m\n' "$__sum"
    else
      printf '%s\n' "$__sum"
    fi
  fi
  if [ "${ETTB_CHK_FAIL:-0}" -gt 0 ]; then
    return "$SK_ERR"
  fi
  return 0
}

# etcd_check_summary_json —— 把本轮检查结果以单行 JSON 输出（stdout）
etcd_check_summary_json() {
  printf '{"toolbox":"etcdtoolbox","title":"%s","ok":%s,"warn":%s,"fail":%s,"skip":%s}\n' \
    "$(etcd_json_escape "${ETTB_CHK_TITLE:-}")" \
    "${ETTB_CHK_OK:-0}" "${ETTB_CHK_WARN:-0}" \
    "${ETTB_CHK_FAIL:-0}" "${ETTB_CHK_SKIP:-0}"
  return 0
}

# ---------- 小工具 ----------

# etcd_json_escape STR —— JSON 字符串转义（只处理控制字符、反斜杠与引号）
etcd_json_escape() {
  local __s=${1:-}
  __s=$(printf '%s' "$__s" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr '\n\t' '  ')
  printf '%s' "$__s"
}

# etcd_count_lines —— 从 stdin 数行数，空输入算 0
etcd_count_lines() {
  local __n=0 __l=""
  while IFS= read -r __l || [ -n "$__l" ]; do
    __n=$((__n + 1))
  done
  printf '%s\n' "$__n"
  return 0
}

# etcd_is_number V —— 是十进制数字返回 0
etcd_is_number() {
  case "${1:-}" in
    '' | *[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

# etcd_suggest_action BAD ACTION1 ACTION2... —— 未知输入时用编辑距离给建议
# 包一层 shellkit 的 str_suggest；BAD 与候选完全相同或没有候选时只报错。
# 用法（命令的未知分支）：etcd_suggest_action "$__action" a b c; return ${SK_USAGE}
# @exitcode 0 总是（错误信息已打到 stderr，调用方自己 return SK_USAGE）
# @stability stable
etcd_suggest_action() {
  local __bad=${1:-} __best=""
  shift
  if [ "$#" -eq 0 ]; then
    return 0
  fi
  __best=$(str_suggest "$__bad" "$@" 2>/dev/null) || __best=""
  if [ -n "$__best" ] && [ "$__best" != "$__bad" ]; then
    log_error "未知输入: ${__bad}（可用: $*）"
    log_info "你是想输入 ${__best} 吗？"
  else
    log_error "未知输入: ${__bad}（可用: $*）"
  fi
  return 0
}

# etcd_validated VALIDATE_FN VALUE —— 调 shellkit validate_*，失败把原因说清楚
# 用法：etcd_validated validate_port "$__port" || return $?
# @exitcode 0 校验通过
# @exitcode 2 校验失败（SK_USAGE）
# @stability stable
etcd_validated() {
  local __fn=${1:-} __val=${2:-}
  if "$__fn" "$__val"; then
    return 0
  fi
  log_error "输入无效: ${__val}（${SK_VALIDATE_ERR:-校验失败}）"
  return "$SK_USAGE"
}

# etcd_tool_version CMD —— 工具版本号（各家参数不一致，逐个试）
etcd_tool_version() {
  local __c=${1:-} __line=""
  if [ -z "$__c" ] || ! os_has_cmd "$__c"; then
    printf '\n'
    return 1
  fi
  __line=$("$__c" --version 2>/dev/null | head -1)
  if [ -z "$__line" ]; then
    __line=$("$__c" -V 2>/dev/null | head -1)
  fi
  if [ -z "$__line" ]; then
    __line=$("$__c" -v 2>/dev/null | head -1)
  fi
  printf '%s\n' "${__line:-?}"
  return 0
}

# etcd_percent_used MOUNTPOINT —— 磁盘已用百分比（整数）；取不到输出空
etcd_percent_used() {
  local __mp=${1:-} __p=""
  __p=$(df -P "$__mp" 2>/dev/null | awk 'NR==2 {gsub(/%/,"",$5); print $5}')
  if etcd_is_number "$__p"; then
    printf '%s\n' "$__p"
    return 0
  fi
  printf '\n'
  return 1
}

# etcd_human_size BYTES —— 人类可读大小
etcd_human_size() {
  local __b=${1:-0} __u=0
  etcd_is_number "$__b" || __b=0
  while [ "$__b" -ge 1024 ] && [ "$__u" -lt 4 ]; do
    __b=$((__b / 1024))
    __u=$((__u + 1))
  done
  case "$__u" in
    0) printf '%sB\n' "$__b" ;;
    1) printf '%sK\n' "$__b" ;;
    2) printf '%sM\n' "$__b" ;;
    3) printf '%sG\n' "$__b" ;;
    *) printf '%sT\n' "$__b" ;;
  esac
  return 0
}

# etcd_load_avg OUTVAR —— 1/5/15 分钟负载写入 OUTVAR（空格分隔）；取不到为空
# 内部局部变量用 __lin_lavg_* 前缀：出参名与内部局部同名时 printf -v 会
# 静默写回本函数作用域（shellkit 出参链陷阱），前缀能把它挡在名单外。
etcd_load_avg() {
  local __tgt=${1:-} __lin_lavg_raw=""
  if [ -z "$__tgt" ]; then
    return "$SK_USAGE"
  fi
  __lin_lavg_raw=$(awk '{print $1" "$2" "$3}' /proc/loadavg 2>/dev/null || uptime | sed -n 's/.*load average[s]*: *//p' | tr ',' ' ')
  printf -v "$__tgt" '%s' "$__lin_lavg_raw"
  return 0
}

# ---------- 实例配置（KEY=VALUE；不 source）----------

# etcd_instance_dir —— 实例 profile 目录（默认 ~/.etcdtoolbox/instances）
etcd_instance_dir() {
  local __d=""
  __d=$(etcd_conf ETTB_INSTANCE_DIR "${HOME}/.etcdtoolbox/instances")
  printf '%s\n' "$__d"
}

etcd_instance_valid_name() {
  case "${1:-}" in
    '' | .* | *[!A-Za-z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}

etcd_instance_file() {
  local __n=${1:-} __d=""
  etcd_instance_valid_name "$__n" || return 2
  __d=$(etcd_instance_dir)
  printf '%s/%s.conf\n' "$__d" "$__n"
}

# etcd_profile_get FILE KEY DEFAULT —— 从实例 profile 取一项
etcd_profile_get() {
  local __f=${1:-} __k=${2:-} __d=${3:-} __v=""
  [ -r "$__f" ] || {
    printf '%s\n' "$__d"
    return 0
  }
  __v=$(awk -v want="$__k" '
    /^[[:space:]]*#/ { next }
    {
      eq = index($0, "=")
      if (eq == 0) next
      k = substr($0, 1, eq - 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
      if (k == want) {
        v = substr($0, eq + 1)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
        out = v
      }
    }
    END { print out }
  ' "$__f")
  printf '%s\n' "${__v:-$__d}"
}

etcd_instance_current() {
  local __d="" __n=""
  __d=$(etcd_instance_dir)
  [ -r "$__d/.current" ] || return 3
  __n=$(tr -d '[:space:]' <"$__d/.current" 2>/dev/null) || return 3
  [ -n "$__n" ] || return 3
  printf '%s\n' "$__n"
}

# ---------- 客户端 ----------

etcd_client_bin() {
  local __b=""
  __b=$(etcd_conf ETTB_CLIENT "etcdctl")
  printf '%s\n' "$__b"
}

etcd_client_available() {
  local __b=""
  __b=$(etcd_client_bin)
  os_has_cmd "$__b"
}

etcd_client_info() {
  local __b="" __l=""
  __b=$(etcd_client_bin)
  if ! os_has_cmd "$__b"; then
    printf 'client: %s (missing)\n' "$__b"
    return 1
  fi
  __l=$(etcd_tool_version "$__b")
  printf 'client: %s\n' "$__l"
  return 0
}

# ---------- 统一连接参数接口 ----------
# 所有连接类 API 接受可选连接参数：
#   --endpoints URL  --cacert FILE  --cert FILE  --key FILE
#   --insecure-skip-tls-verify
# 未显式传入时回落到 ETTB_ENDPOINTS / ETTB_CACERT / ETTB_CERT / ETTB_KEY
# （优先级：显式参数 > 环境变量 > config 文件 > 内置默认值）。
# 调用方（如 k8stoolbox）可以把自己的连接信息解析后显式传入，
# 本工具箱不读取任何 K8S_* 配置。

_ETCD_CONN_ARGS=()
_ETCD_CONN_EP_SET=0
_ETCD_CONN_EP=""
_ETCD_CONN_CA_SET=0
_ETCD_CONN_CA=""
_ETCD_CONN_CERT_SET=0
_ETCD_CONN_CERT=""
_ETCD_CONN_KEY_SET=0
_ETCD_CONN_KEY=""
_ETCD_CONN_INSECURE=0
_ETCD_CONN_ANY_SET=0

# _etcd_conn_parse [连接参数...] —— 解析连接参数到内部覆盖变量
_etcd_conn_parse() {
  _ETCD_CONN_EP_SET=0
  _ETCD_CONN_EP=""
  _ETCD_CONN_CA_SET=0
  _ETCD_CONN_CA=""
  _ETCD_CONN_CERT_SET=0
  _ETCD_CONN_CERT=""
  _ETCD_CONN_KEY_SET=0
  _ETCD_CONN_KEY=""
  _ETCD_CONN_INSECURE=0
  _ETCD_CONN_ANY_SET=0
  while [ "$#" -gt 0 ]; do
    case "${1:-}" in
      --endpoints)
        shift
        [ "$#" -gt 0 ] || { log_error "--endpoints 缺少参数值"; return "$SK_USAGE"; }
        _ETCD_CONN_EP=$1
        _ETCD_CONN_EP_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --endpoints=*)
        _ETCD_CONN_EP=${1#*=}
        _ETCD_CONN_EP_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --cacert)
        shift
        [ "$#" -gt 0 ] || { log_error "--cacert 缺少参数值"; return "$SK_USAGE"; }
        _ETCD_CONN_CA=$1
        _ETCD_CONN_CA_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --cacert=*)
        _ETCD_CONN_CA=${1#*=}
        _ETCD_CONN_CA_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --cert)
        shift
        [ "$#" -gt 0 ] || { log_error "--cert 缺少参数值"; return "$SK_USAGE"; }
        _ETCD_CONN_CERT=$1
        _ETCD_CONN_CERT_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --cert=*)
        _ETCD_CONN_CERT=${1#*=}
        _ETCD_CONN_CERT_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --key)
        shift
        [ "$#" -gt 0 ] || { log_error "--key 缺少参数值"; return "$SK_USAGE"; }
        _ETCD_CONN_KEY=$1
        _ETCD_CONN_KEY_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --key=*)
        _ETCD_CONN_KEY=${1#*=}
        _ETCD_CONN_KEY_SET=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --insecure-skip-tls-verify)
        _ETCD_CONN_INSECURE=1
        _ETCD_CONN_ANY_SET=1
        ;;
      --insecure-skip-tls-verify=*)
        _ETCD_CONN_ANY_SET=1
        case "${1#*=}" in
          1 | true | TRUE | yes | on) _ETCD_CONN_INSECURE=1 ;;
          *) _ETCD_CONN_INSECURE=0 ;;
        esac
        ;;
      *)
        log_error "未知连接参数: ${1:-}"
        return "$SK_USAGE"
        ;;
    esac
    shift
  done
  return 0
}

# _etcd_conn_resolve [strict|loose] —— 解析连接参数并组装 _ETCD_CONN_ARGS
_etcd_conn_resolve() {
  local __strict=${1:-strict}
  local __ep="" __ca="" __cert="" __key=""

  if [ "${_ETCD_CONN_EP_SET:-0}" = "1" ]; then
    __ep=${_ETCD_CONN_EP:-}
  else
    __ep=$(etcd_conf ETTB_ENDPOINTS "https://127.0.0.1:2379")
  fi
  if [ "${_ETCD_CONN_CA_SET:-0}" = "1" ]; then
    __ca=${_ETCD_CONN_CA:-}
  else
    __ca=$(etcd_conf ETTB_CACERT "")
  fi
  if [ "${_ETCD_CONN_CERT_SET:-0}" = "1" ]; then
    __cert=${_ETCD_CONN_CERT:-}
  else
    __cert=$(etcd_conf ETTB_CERT "")
  fi
  if [ "${_ETCD_CONN_KEY_SET:-0}" = "1" ]; then
    __key=${_ETCD_CONN_KEY:-}
  else
    __key=$(etcd_conf ETTB_KEY "")
  fi

  if [ -z "$__ep" ]; then
    log_error "etcd endpoints 为空（配置 ETTB_ENDPOINTS 或传 --endpoints）"
    return "$SK_PRECOND"
  fi
  if { [ -n "$__cert" ] && [ -z "$__key" ]; } || { [ -z "$__cert" ] && [ -n "$__key" ]; }; then
    log_error "etcd 客户端证书不完整：--cert 与 --key 需同时提供"
    return "$SK_PRECOND"
  fi
  if [ "$__strict" = "strict" ]; then
    if [ -n "$__ca" ] && [ ! -r "$__ca" ]; then
      log_error "etcd CA 证书不可读: $__ca"
      return "$SK_PRECOND"
    fi
    if [ -n "$__cert" ] && { [ ! -r "$__cert" ] || [ ! -r "$__key" ]; }; then
      log_error "etcd 客户端证书不可读: $__cert / $__key"
      return "$SK_PRECOND"
    fi
  fi

  _ETCD_CONN_ARGS=()
  _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--endpoints=$__ep"
  if [ -n "$__ca" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--cacert=$__ca"
  fi
  if [ -n "$__cert" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--cert=$__cert"
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--key=$__key"
  fi
  if [ "${_ETCD_CONN_INSECURE:-0}" = "1" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--insecure-skip-tls-verify=true"
  fi
  return 0
}

# _etcd_conn_build_explicit —— 只透传显式给出的连接参数，不回落配置文件
_etcd_conn_build_explicit() {
  _ETCD_CONN_ARGS=()
  if [ -n "${_ETCD_CONN_EP:-}" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--endpoints=${_ETCD_CONN_EP}"
  fi
  if [ -n "${_ETCD_CONN_CA:-}" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--cacert=${_ETCD_CONN_CA}"
  fi
  if [ -n "${_ETCD_CONN_CERT:-}" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--cert=${_ETCD_CONN_CERT}"
  fi
  if [ -n "${_ETCD_CONN_KEY:-}" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--key=${_ETCD_CONN_KEY}"
  fi
  if [ "${_ETCD_CONN_INSECURE:-0}" = "1" ]; then
    _ETCD_CONN_ARGS[${#_ETCD_CONN_ARGS[@]}]="--insecure-skip-tls-verify=true"
  fi
  return 0
}

# etcd_cli_conn_build [INSTANCE] [ENDPOINTS] [CACERT] [CERT] [KEY]
# 给命令层用：把实例 profile + 命令行显式覆盖组装成参数数组 _ETCD_CLI_CONN_ARGS。
# INSTANCE 为空时尝试当前实例；当前实例也没有则全部回落配置/默认值。
etcd_cli_conn_build() {
  local __inst=${1:-} __ep=${2:-} __ca=${3:-} __cert=${4:-} __key=${5:-}
  local __file=""
  _ETCD_CLI_CONN_ARGS=()
  if [ -z "$__inst" ]; then
    __inst=$(etcd_instance_current 2>/dev/null || true)
  fi
  if [ -n "$__inst" ]; then
    __file=$(etcd_instance_file "$__inst") || {
      log_error "实例名非法: $__inst"
      return "$SK_USAGE"
    }
    [ -r "$__file" ] || {
      log_error "实例不存在: $__inst"
      return "$SK_PRECOND"
    }
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--endpoints"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$(etcd_profile_get "$__file" ETTB_ENDPOINTS "")"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--cacert"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$(etcd_profile_get "$__file" ETTB_CACERT "")"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--cert"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$(etcd_profile_get "$__file" ETTB_CERT "")"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--key"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$(etcd_profile_get "$__file" ETTB_KEY "")"
  fi
  if [ -n "$__ep" ]; then
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--endpoints"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$__ep"
  fi
  if [ -n "$__ca" ]; then
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--cacert"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$__ca"
  fi
  if [ -n "$__cert" ]; then
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--cert"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$__cert"
  fi
  if [ -n "$__key" ]; then
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="--key"
    _ETCD_CLI_CONN_ARGS[${#_ETCD_CLI_CONN_ARGS[@]}]="$__key"
  fi
  return 0
}

# ---------- 领域 API：快照 ----------

# etcd_snapshot_save FILE [连接参数...] —— etcdctl snapshot save
# @exitcode 0 成功
# @exitcode 2 参数错
# @exitcode 3 缺 etcdctl / 连接配置不完整 / 证书不可读
# @stability stable
etcd_snapshot_save() {
  local __snap=${1:-} __bin="" __dir=""
  if [ -z "$__snap" ]; then
    log_error "用法: etcd_snapshot_save <snapshot-file> [连接参数...]"
    return "$SK_USAGE"
  fi
  shift
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?

  __dir=$(dirname "$__snap")
  if [ -n "$__dir" ] && [ "$__dir" != "." ] && [ ! -d "$__dir" ]; then
    fs_ensure_dir "$__dir" 700 || return "$SK_ERR"
  fi
  if ! run --no-die env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} snapshot save "$__snap"; then
    log_error "etcd 快照保存失败: $__snap"
    return "$SK_ERR"
  fi
  if [ ! -s "$__snap" ]; then
    log_error "etcd 快照文件未生成: $__snap"
    return "$SK_ERR"
  fi
  chmod 600 "$__snap" 2>/dev/null || true
  return 0
}

# etcd_snapshot_status FILE —— 输出 etcdctl snapshot status（stdout 数据）
# @exitcode 0 成功
# @exitcode 3 快照不存在 / 缺 etcdctl
# @exitcode 5 快照无法解析
# @stability stable
etcd_snapshot_status() {
  local __snap=${1:-} __bin=""
  if [ -z "$__snap" ]; then
    log_error "用法: etcd_snapshot_status <snapshot-file>"
    return "$SK_USAGE"
  fi
  if [ ! -f "$__snap" ]; then
    log_error "快照不存在: $__snap"
    return "$SK_PRECOND"
  fi
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  if ! env ETCDCTL_API=3 "$__bin" snapshot status "$__snap"; then
    log_error "etcd 快照状态查询失败: $__snap"
    return "$SK_VERIFY"
  fi
  return 0
}

# etcd_snapshot_verify FILE —— 校验快照可用（静默，成功 0 / 失败 5）
# @exitcode 0 合法
# @exitcode 5 快照缺失或校验失败
# @stability stable
etcd_snapshot_verify() {
  local __snap=${1:-} __bin=""
  if [ -z "$__snap" ] || [ ! -f "$__snap" ]; then
    return "$SK_VERIFY"
  fi
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    return "$SK_PRECOND"
  fi
  env ETCDCTL_API=3 "$__bin" snapshot status "$__snap" >/dev/null 2>&1 || return "$SK_VERIFY"
  return 0
}

# etcd_snapshot_restore SNAPSHOT DATA_DIR [连接参数...]
# 只负责把快照恢复到指定 data-dir；停控制面/切换数据目录等编排由调用方负责。
# @exitcode 0 成功
# @exitcode 2 参数错
# @exitcode 3 快照不存在 / 缺 etcdctl
# @exitcode 1 恢复失败
# @stability stable
etcd_snapshot_restore() {
  local __snap=${1:-} __data=${2:-} __bin=""
  if [ -z "$__snap" ] || [ -z "$__data" ]; then
    log_error "用法: etcd_snapshot_restore <snapshot-file> <data-dir> [连接参数...]"
    return "$SK_USAGE"
  fi
  shift 2 || true
  if [ ! -f "$__snap" ]; then
    log_error "快照不存在: $__snap"
    return "$SK_PRECOND"
  fi
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_build_explicit
  fs_ensure_dir "$__data" 700 || return "$SK_ERR"
  if ! run --no-die env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} snapshot restore "$__snap" --data-dir="$__data"; then
    log_error "etcd 快照恢复失败: $__snap -> $__data"
    return "$SK_ERR"
  fi
  return 0
}

# ---------- 领域 API：健康与端点 ----------

# etcd_endpoint_health [连接参数...] —— etcdctl endpoint health
# @exitcode 0 全部健康
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 有端点不健康或查询失败
# @stability stable
etcd_endpoint_health() {
  local __bin=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} endpoint health; then
    log_error "etcd endpoint health 失败"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_health [连接参数...] —— etcd_endpoint_health 的别名
etcd_health() {
  etcd_endpoint_health "$@"
}

# etcd_endpoint_status [连接参数...] —— etcdctl endpoint status -w table
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询失败
# @stability stable
etcd_endpoint_status() {
  local __bin=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} endpoint status -w table; then
    log_error "etcd endpoint status 失败"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_member_list [连接参数...] —— etcdctl member list -w table
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询失败
# @stability stable
etcd_member_list() {
  local __bin=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} member list -w table; then
    log_error "etcd member list 失败"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_db_size [连接参数...] —— 输出每个端点的 dbSize（每行: ENDPOINT<TAB>BYTES）
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询或解析失败
# @stability stable
etcd_db_size() {
  local __bin="" __raw="" __ep="" __size="" __line=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  __raw=$(env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} endpoint status -w json 2>/dev/null) || {
    log_error "etcd endpoint status 查询失败"
    return "$SK_ERR"
  }
  if [ -z "$__raw" ]; then
    log_error "etcd endpoint status 返回为空"
    return "$SK_ERR"
  fi
  while IFS= read -r __line; do
    [ -n "$__line" ] || continue
    __ep=$(printf '%s\n' "$__line" | sed -n 's/.*"Endpoint"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)
    __size=$(printf '%s\n' "$__line" | sed -n 's/.*"dbSize"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | head -n 1)
    if [ -n "$__ep" ]; then
      printf '%s\t%s\n' "$__ep" "${__size:-0}"
    fi
  done <<EOF
$(printf '%s\n' "$__raw" | awk '{ gsub(/\},\{/, "}\n{") ; print }')
EOF
  return 0
}

# etcd_ping_instance [INSTANCE] [连接参数...] —— 用 endpoint health 探测连接，失败返回 SK_NET
etcd_ping_instance() {
  local __inst=${1:-} __f="" __rc=0
  if [ "$#" -gt 0 ]; then shift; fi
  if [ -n "$__inst" ]; then
    __f=$(etcd_instance_file "$__inst") || {
      log_error "实例名非法: $__inst"
      return "$SK_USAGE"
    }
    [ -r "$__f" ] || {
      log_error "实例不存在: $__inst"
      return "$SK_PRECOND"
    }
  fi
  etcd_endpoint_health "$@" >/dev/null 2>&1 || __rc=$?
  if [ "$__rc" -eq 0 ]; then
    return 0
  fi
  if [ "$__rc" -eq "$SK_PRECOND" ]; then
    return "$__rc"
  fi
  return "$SK_NET"
}

# ---------- 领域 API：alarms / leader / raft ----------

# _etcd_json_num LINE KEY —— 从单行 JSON 中取第一个数字字段（内部用）
_etcd_json_num() {
  local __line=${1:-} __key=${2:-} __val=""
  __val=$(printf '%s\n' "$__line" | sed -n 's/.*"'"$__key"'"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p')
  printf '%s' "$__val"
  return 0
}

# etcd_endpoint_status_json [连接参数...] —— etcdctl endpoint status -w json
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询失败
# @stability stable
etcd_endpoint_status_json() {
  local __bin="" __raw=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  __raw=$(env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} endpoint status -w json 2>/dev/null) || {
    log_error "etcd endpoint status 查询失败"
    return "$SK_ERR"
  }
  if [ -z "$__raw" ]; then
    log_error "etcd endpoint status 返回为空"
    return "$SK_ERR"
  fi
  printf '%s\n' "$__raw"
  return 0
}

# etcd_leader [连接参数...] —— 输出当前 leader（leader_id + leader_endpoint）
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询失败
# @stability stable
etcd_leader() {
  local __raw="" __line="" __ep="" __mid="" __leader=""
  local __leader_id="" __leader_ep=""
  __raw=$(etcd_endpoint_status_json "$@") || return $?
  while IFS= read -r __line; do
    [ -n "$__line" ] || continue
    __ep=$(printf '%s\n' "$__line" | sed -n 's/.*"Endpoint"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    __mid=$(_etcd_json_num "$__line" member_id)
    __leader=$(_etcd_json_num "$__line" leader)
    [ -n "$__leader" ] || continue
    [ -n "$__leader_id" ] || __leader_id="$__leader"
    if [ -n "$__mid" ] && [ "$__mid" = "$__leader" ]; then
      __leader_ep="$__ep"
    fi
  done <<EOF
$(printf '%s\n' "$__raw" | awk '{ gsub(/\},\{/, "}\n{") ; print }')
EOF
  printf 'leader_id=%s\nleader_endpoint=%s\n' "${__leader_id:-0}" "${__leader_ep:--}"
  return 0
}

# etcd_raft_status [连接参数...] —— 输出各成员 leader/raft 状态表
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询失败
# @stability stable
etcd_raft_status() {
  local __raw="" __line="" __ep="" __mid="" __leader="" __term="" __idx="" __applied=""
  __raw=$(etcd_endpoint_status_json "$@") || return $?
  printf 'ENDPOINT\tMEMBER_ID\tLEADER\tRAFT_TERM\tRAFT_INDEX\tRAFT_APPLIED_INDEX\n'
  while IFS= read -r __line; do
    [ -n "$__line" ] || continue
    __ep=$(printf '%s\n' "$__line" | sed -n 's/.*"Endpoint"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
    [ -n "$__ep" ] || continue
    __mid=$(_etcd_json_num "$__line" member_id)
    __leader=$(_etcd_json_num "$__line" leader)
    __term=$(_etcd_json_num "$__line" raftTerm)
    __idx=$(_etcd_json_num "$__line" raftIndex)
    __applied=$(_etcd_json_num "$__line" raftAppliedIndex)
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$__ep" "${__mid:--}" "${__leader:--}" "${__term:--}" "${__idx:--}" "${__applied:--}"
  done <<EOF
$(printf '%s\n' "$__raw" | awk '{ gsub(/\},\{/, "}\n{") ; print }')
EOF
  return 0
}

# etcd_alarm_list [连接参数...] —— etcdctl alarm list
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 查询失败
# @stability stable
etcd_alarm_list() {
  local __bin=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} alarm list; then
    log_error "etcd alarm list 失败"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_alarm_disarm [连接参数...] —— etcdctl alarm disarm（解除所有告警）
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 执行失败
# @stability stable
etcd_alarm_disarm() {
  local __bin=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} alarm disarm; then
    log_error "etcd alarm disarm 失败"
    return "$SK_ERR"
  fi
  return 0
}

# ---------- 领域 API：成员管理与维护操作 ----------

# etcd_member_add NAME PEER_URLS [连接参数...] —— etcdctl member add
# @exitcode 0 成功
# @exitcode 2 参数错
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 执行失败
# @stability stable
etcd_member_add() {
  local __name=${1:-} __urls=${2:-} __bin=""
  if [ -z "$__name" ] || [ -z "$__urls" ]; then
    log_error "用法: etcd_member_add <name> <peer-urls> [连接参数...]"
    return "$SK_USAGE"
  fi
  shift 2 || true
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} member add "$__name" --peer-urls="$__urls"; then
    log_error "etcd member add 失败: $__name"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_member_remove MEMBER_ID [连接参数...] —— etcdctl member remove
# @exitcode 0 成功
# @exitcode 2 member ID 非法
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 执行失败
# @stability stable
etcd_member_remove() {
  local __id=${1:-} __bin=""
  case "$__id" in
    '' | *[!A-Fa-f0-9]*)
      log_error "member ID 非法: ${__id:-（空）}"
      return "$SK_USAGE"
      ;;
  esac
  shift || true
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} member remove "$__id"; then
    log_error "etcd member remove 失败: $__id"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_defrag [连接参数...] —— etcdctl defrag
# @exitcode 0 成功
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 执行失败
# @stability stable
etcd_defrag() {
  local __bin=""
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} defrag; then
    log_error "etcd defrag 失败"
    return "$SK_ERR"
  fi
  return 0
}

# etcd_compact REVISION [连接参数...] —— etcdctl compact
# @exitcode 0 成功
# @exitcode 2 revision 非法
# @exitcode 3 缺 etcdctl / 连接配置不完整
# @exitcode 1 执行失败
# @stability stable
etcd_compact() {
  local __rev=${1:-} __bin=""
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
  shift || true
  __bin=$(etcd_client_bin)
  if ! os_has_cmd "$__bin"; then
    log_error "缺少 etcd 客户端: $__bin"
    return "$SK_PRECOND"
  fi
  _etcd_conn_parse "$@" || return $?
  _etcd_conn_resolve strict || return $?
  if ! env ETCDCTL_API=3 "$__bin" ${_ETCD_CONN_ARGS[@]+"${_ETCD_CONN_ARGS[@]}"} compact "$__rev"; then
    log_error "etcd compact 失败: revision=$__rev"
    return "$SK_ERR"
  fi
  return 0
}
