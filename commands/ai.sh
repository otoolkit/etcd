#!/usr/bin/env bash
#
# ai 子命令 —— 给 AI agent 的机器接口。动作：guide（默认）| commands | recipes

cmd_ai() {
  local __action=""
  cli_opt_init
  cli_opts "$@" || return $?
  __action=${SK_OPTS_LEFT[0]:-guide}
  case "$__action" in
    guide) ai_guide || return $? ;;
    commands) ai_commands || return $? ;;
    recipes) ai_recipes || return $? ;;
    *)
      etcd_suggest_action "$__action" guide commands recipes
      return "$SK_USAGE"
      ;;
  esac
  return 0
}

ai_guide() {
  cat <<'EOF'
# ETCDToolbox AI 使用指南

- 机器可读命令清单: etcdtoolbox ai commands
- 任务配方: etcdtoolbox ai recipes
- 完整离线参考: etcdtoolbox llms
- 连接参数: --endpoints / --cacert / --cert / --key；也可用 instance profile
- 快照恢复是高危操作，默认演练，显式 --apply 才执行。
- stdout 只输出数据；日志与进度在 stderr。
- --json 输出为单行合法 JSON；巡检命令退出码 1 表示有 FAIL 项。
- 退出码: 0 成功 / 1 一般错误或巡检 FAIL / 2 用法错 / 3 前置不满足 / 4 网络失败 / 5 校验失败。
EOF
  return 0
}

ai_commands() {
  local __i=0 __total=0
  __total=${#ETTB_REG_NAME[@]}
  printf '# name\tgroup\trisk\trequires\tusage\tdesc\n'
  while [ "$__i" -lt "$__total" ]; do
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
      "${ETTB_REG_NAME[$__i]}" "${ETTB_REG_GROUP[$__i]}" \
      "${ETTB_REG_RISK[$__i]}" "${ETTB_REG_REQUIRES[$__i]}" \
      "${ETTB_REG_USAGE[$__i]}" "${ETTB_REG_DESC[$__i]}"
    __i=$((__i + 1))
  done
  return 0
}

ai_recipes() {
  cat <<'EOF'
# task	command	note
一屏概况	etcdtoolbox info	只读；输出客户端与当前 profile
注册连接	etcdtoolbox instance add prod --endpoints https://10.0.0.11:2379 --cacert ca.crt --cert server.crt --key server.key	文件写入 ~/.etcdtoolbox/instances
连通性探测	etcdtoolbox ping -i prod	失败返回 4
端点健康	etcdtoolbox endpoint health -i prod	etcdctl endpoint health
端点状态	etcdtoolbox endpoint status -i prod	etcdctl endpoint status -w table
成员列表	etcdtoolbox endpoint members -i prod	etcdctl member list -w table
DB 大小	etcdtoolbox endpoint db-size -i prod	输出 ENDPOINT<TAB>BYTES
告警列表	etcdtoolbox endpoint alarms -i prod	etcdctl alarm list
Leader	etcdtoolbox endpoint leader -i prod	输出 leader_id / leader_endpoint
RAFT	etcdtoolbox endpoint raft -i prod	各成员 member_id/leader/term/index
成员加入	etcdtoolbox member add etcd-4 --peer-urls https://10.0.0.14:2380 -i prod --apply	默认演练，--apply 才执行
成员移除	etcdtoolbox member remove <id> -i prod --apply	默认演练，--apply 才执行
清理碎片	etcdtoolbox maintenance defrag -i prod --apply	默认演练，--apply 才执行
压缩 revision	etcdtoolbox maintenance compact REV -i prod --apply	默认演练，--apply 才执行
解除告警	etcdtoolbox maintenance alarm-disarm -i prod --apply	默认演练，--apply 才执行
快照保存	etcdtoolbox snapshot save /tmp/etcd.snapshot -i prod	etcdctl snapshot save
快照校验	etcdtoolbox snapshot verify /tmp/etcd.snapshot	校验失败返回 5
快照恢复	etcdtoolbox snapshot restore /tmp/etcd.snapshot --data-dir /var/lib/etcd-restore --apply	只恢复快照到 data-dir，不编排停服
离线速查	etcdtoolbox cheat show snapshot	etcd 命令速查
EOF
  return 0
}

ettb_cmd ai "AI 机器接口（guide/commands/recipes）" "ai [guide|commands|recipes]" \
  --group "扩展与基础" --risk low
