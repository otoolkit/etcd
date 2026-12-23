#!/usr/bin/env bash
#
# cheat 子命令：离线命令速查。动作：list（默认）| show TOPIC

cmd_cheat() {
  local __action=""
  cli_opt_init
  cli_opts "$@" || return $?
  __action=${SK_OPTS_LEFT[0]:-list}
  case "$__action" in
    list) cheat_list ;;
    show)
      if [ -z "${SK_OPTS_LEFT[1]:-}" ]; then
        log_error "用法: etcdtoolbox cheat show <topic>"
        return "$SK_USAGE"
      fi
      cheat_show "${SK_OPTS_LEFT[1]}"
      ;;
    *)
      etcd_suggest_action "$__action" list show
      return "$SK_USAGE"
      ;;
  esac
  return $?
}

cheat_list() {
  cat <<'EOF'
snapshot    快照 save / status / verify / restore
endpoint    端点健康/状态/告警/leader/raft
member      成员 list / add / remove
maintenance 维护操作（defrag / compact / alarm-disarm）
keys        key 查询
etcd        etcd 速查总览
EOF
  return 0
}

cheat_show() {
  local __topic=${1:-}
  case "$__topic" in
    snapshot)
      cat <<'EOF'
etcdtoolbox snapshot save /tmp/etcd.snapshot -i INSTANCE
etcdtoolbox snapshot status /tmp/etcd.snapshot
etcdtoolbox snapshot verify /tmp/etcd.snapshot
etcdtoolbox snapshot restore /tmp/etcd.snapshot --data-dir /var/lib/etcd-restore --apply

# 手工 etcdctl（kubeadm 默认证书路径）
export ETCDCTL_API=3
etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  snapshot save /tmp/etcd.snapshot
etcdctl snapshot status /tmp/etcd.snapshot
etcdctl snapshot restore /tmp/etcd.snapshot --data-dir=/var/lib/etcd-restore
EOF
      ;;
    endpoint)
      cat <<'EOF'
etcdtoolbox endpoint health -i INSTANCE
etcdtoolbox endpoint status -i INSTANCE
etcdtoolbox endpoint db-size -i INSTANCE
etcdtoolbox endpoint alarms -i INSTANCE
etcdtoolbox endpoint leader -i INSTANCE
etcdtoolbox endpoint raft -i INSTANCE

# 手工 etcdctl
etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  endpoint health
etcdctl endpoint status -w table
EOF
      ;;
    member)
      cat <<'EOF'
etcdtoolbox member list -i INSTANCE
etcdtoolbox member add etcd-4 --peer-urls https://10.0.0.14:2380 -i INSTANCE --apply
etcdtoolbox member remove <member-id> -i INSTANCE --apply

# 手工 etcdctl
etcdctl member list -w table
etcdctl member add etcd-4 --peer-urls=https://10.0.0.14:2380
etcdctl member remove <member-id>
EOF
      ;;
    maintenance)
      cat <<'EOF'
etcdtoolbox maintenance defrag -i INSTANCE --apply
etcdtoolbox maintenance compact 100 -i INSTANCE --apply
etcdtoolbox maintenance alarm-disarm -i INSTANCE --apply

# 手工 etcdctl
etcdctl alarm list
etcdctl alarm disarm
etcdctl defrag
etcdctl compact 100
EOF
      ;;
    keys)
      cat <<'EOF'
ETCDCTL_API=3 etcdctl get /registry --prefix --keys-only | head
ETCDCTL_API=3 etcdctl get /mykey
ETCDCTL_API=3 etcdctl put /mykey 'value'
ETCDCTL_API=3 etcdctl del /mykey
EOF
      ;;
    etcd)
      cat <<'EOF'
## etcd 速查
ETCDCTL_API=3 etcdctl --endpoints=https://127.0.0.1:2379 \
  --cacert=/etc/kubernetes/pki/etcd/ca.crt \
  --cert=/etc/kubernetes/pki/etcd/server.crt \
  --key=/etc/kubernetes/pki/etcd/server.key \
  endpoint health

etcdctl endpoint status -w table
etcdctl snapshot save /tmp/etcd.snapshot
etcdctl snapshot status /tmp/etcd.snapshot
etcdctl snapshot restore /tmp/etcd.snapshot --data-dir=/var/lib/etcd-restore

# 查 key
etcdctl get /registry --prefix --keys-only | head

# 用 etcdtoolbox 封装（推荐）
etcdtoolbox instance add local --endpoints https://127.0.0.1:2379 \
  --cacert /etc/kubernetes/pki/etcd/ca.crt \
  --cert /etc/kubernetes/pki/etcd/server.crt \
  --key /etc/kubernetes/pki/etcd/server.key
etcdtoolbox endpoint health -i local
etcdtoolbox snapshot save /tmp/etcd.snapshot -i local
EOF
      ;;
    *)
      etcd_suggest_action "$__topic" snapshot endpoint member maintenance keys etcd
      return "$SK_USAGE"
      ;;
  esac
  return 0
}

ettb_cmd cheat "离线命令速查" "cheat [list|show TOPIC]" \
  --group "收集与工具" --risk low
