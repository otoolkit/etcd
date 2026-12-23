# ETCDToolbox

[![OToolkit 官网](https://img.shields.io/badge/🌐-OToolkit%20官网-0d7a5f)](https://otoolkit.github.io/)

离线可用、可交互、可扩展的 etcd 运维工具箱（CLI：`etcdtoolbox`）。专注 etcd 引擎/客户端能力，既可以直接管理普通 etcd 集群，也可以被 `k8stoolbox` 通过 `use_toolbox etcd` 复用。

> 当前版本 **0.2.0**：连接 profile、统一连接参数接口、端点健康/状态、告警与 leader/raft 状态、成员管理、快照 save/status/verify/restore 以及 defrag/compact 维护操作原语已实现。

> 统一官网：[OToolkit 工具箱矩阵](https://otoolkit.github.io/toolboxes/) · 人工使用：[离线使用指南](https://otoolkit.github.io/usage/) · 可选 AI：[AI 使用指南](https://otoolkit.github.io/ai-guide/) / [llms.txt](https://otoolkit.github.io/llms.txt) · 所属组织：[OToolkit](https://github.com/otoolkit)

> 离线、无 AI 也能完整使用：直接运行 `etcdtoolbox` 进入交互菜单，`etcdtoolbox --help` / `doctor` / `cheat` 均随包提供。

## 与 k8stoolbox 的分层

- 本工具箱负责 **etcd 引擎/客户端能力**：连接参数与证书处理、endpoint health/status、alarms、leader/raft、member list/add/remove、db size、snapshot save/status/verify/restore、defrag/compact。它不读取 `K8S_*` / `ETCD_*` 配置，也不依赖 k8s。
- `k8stoolbox` 保留 **Kubernetes 控制面编排与现场约定**：k3s/kubeadm 默认证书路径、备份目录与 manifest 契约、恢复时停控制面/切换数据目录/重启 kubelet 或 k3s、巡检上下文。需要 etcd 能力时按需 `use_toolbox etcd` 调用本工具箱的 `etcd_*` API。
- 本仓库目录名为 `etcd`、CLI 为 `etcdtoolbox`；安装目录默认 `~/.local/share/etcd`，这样 `use_toolbox etcd` 可以在同级目录 / `~/.local/share/etcd` 找到它。

## 安装

```bash
# 在线：拉最新 Release，校验 SHA256 后装到 ~/.local/share/etcd
curl -fsSL https://raw.githubusercontent.com/otoolkit/etcd/main/install.sh | bash

# 离线：克隆/拷贝仓库后本地装（不联网）
./install.sh

# 卸载
./install.sh --uninstall --yes
```

软链默认落在 `~/.local/bin/etcdtoolbox`；`--prefix` / `--link-dir` 可改位置。

## 快速开始

    ./bin/etcdtoolbox --help
    ./bin/etcdtoolbox version
    ./bin/etcdtoolbox doctor
    ./bin/etcdtoolbox llms

    ./bin/etcdtoolbox instance add local \
      --endpoints https://127.0.0.1:2379 \
      --cacert /etc/kubernetes/pki/etcd/ca.crt \
      --cert /etc/kubernetes/pki/etcd/server.crt \
      --key /etc/kubernetes/pki/etcd/server.key
    ./bin/etcdtoolbox instance use local
    ./bin/etcdtoolbox instance validate local
    ./bin/etcdtoolbox info
    ./bin/etcdtoolbox endpoint health
    ./bin/etcdtoolbox endpoint status
    ./bin/etcdtoolbox snapshot save /tmp/etcd.snapshot
    ./bin/etcdtoolbox snapshot verify /tmp/etcd.snapshot

## 命令

| 命令 | 说明 |
|---|---|
| `version` | 打印工具箱、API 与 ShellKit 版本 |
| `doctor` | 运行环境与工具链自检 |
| `llms` | 打印离线 AI 参考（docs/llms.txt） |
| `ai [guide\|commands\|recipes]` | AI Agent 机器接口 |
| `cheat [list\|show TOPIC]` | 离线命令速查（snapshot/endpoint/member/maintenance/keys/etcd） |
| `instance` | 连接 profile 管理（list/path/show/add/use/current/remove/validate） |
| `info [-i NAME]` | 工具箱与连接 profile 概况（只读） |
| `ping [-i NAME]` | 端点连通性/健康探测（失败返回 4） |
| `health [scope] [--json]` | 工具箱基础健康巡检（退出码 1 表示有 FAIL） |
| `endpoint <health\|status\|members\|db-size\|alarms\|leader\|raft>` | 端点健康/状态、成员列表、DB 大小、告警、leader 与 raft 状态 |
| `member <list\|add\|remove>` | 成员列表、加入与移除（add/remove 默认演练，--apply 才执行） |
| `snapshot <save\|status\|verify\|restore>` | 快照保存、状态、校验与恢复到指定 data-dir |
| `maintenance <defrag\|compact\|alarm-disarm>` | 维护操作（默认演练，--apply 才执行） |
| `extend` | 扩展管理（list/path/new/doc） |
| `embed` | 嵌出基础库到其他工程（to DIR / api） |
| `api` | 打印公开 API |

## 连接参数与 profile

取值优先级：**显式参数 > 环境变量 > config 文件 > 内置默认值**。

- `ETTB_ENDPOINTS`：默认 `https://127.0.0.1:2379`
- `ETTB_CACERT` / `ETTB_CERT` / `ETTB_KEY`：TLS 证书；`--cert` 与 `--key` 需成对，CA 可单独提供
- `ETTB_CLIENT`：客户端二进制，默认 `etcdctl`
- CLI 参数：`--endpoints URL`、`--cacert FILE`、`--cert FILE`、`--key FILE`

profile 保存在 `~/.etcdtoolbox/instances/<name>.conf`，只使用 `KEY=VALUE`，不 `source`：

    ETTB_ENDPOINTS=https://127.0.0.1:2379
    ETTB_CACERT=/etc/kubernetes/pki/etcd/ca.crt
    ETTB_CERT=/etc/kubernetes/pki/etcd/server.crt
    ETTB_KEY=/etc/kubernetes/pki/etcd/server.key
    ETTB_ENV=production
    ETTB_TAGS=control-plane

## 快照恢复语义

`snapshot restore` / `etcd_snapshot_restore` 只做一件事：把快照恢复到指定 `--data-dir`。
停止控制面、备份旧数据目录、切换目录、重启服务等编排由调用方负责：

- kubeadm 环境由 `k8stoolbox restore etcd` 编排（停 kube-apiserver 静态 Pod、切换 `/var/lib/etcd`、重启 kubelet）。
- k3s 环境同样由 `k8stoolbox restore etcd` 编排（停 k3s、切换 k3s 的 `server/db/etcd`、重启 k3s）。

## 作为基础库复用（Bash API）

```bash
. /path/to/etcd/lib/bootstrap.sh
etcd_snapshot_save /tmp/etcd.snapshot \
  --endpoints https://127.0.0.1:2379 \
  --cacert /etc/kubernetes/pki/etcd/ca.crt \
  --cert /etc/kubernetes/pki/etcd/server.crt \
  --key /etc/kubernetes/pki/etcd/server.key
etcd_snapshot_verify /tmp/etcd.snapshot
etcd_health --endpoints https://127.0.0.1:2379 --cacert ca.crt
etcd_endpoint_status --endpoints https://127.0.0.1:2379
etcd_member_list --endpoints https://127.0.0.1:2379
etcd_db_size --endpoints https://127.0.0.1:2379
etcd_leader --endpoints https://127.0.0.1:2379
etcd_raft_status --endpoints https://127.0.0.1:2379
etcd_alarm_list --endpoints https://127.0.0.1:2379
etcd_member_add etcd-4 https://10.0.0.14:2380 --endpoints https://127.0.0.1:2379
etcd_member_remove <member-id> --endpoints https://127.0.0.1:2379
etcd_defrag --endpoints https://127.0.0.1:2379
etcd_compact 100 --endpoints https://127.0.0.1:2379
etcd_snapshot_restore /tmp/etcd.snapshot /var/lib/etcd-restore
```

统一连接参数接口支持：`--endpoints URL`、`--cacert FILE`、`--cert FILE`、`--key FILE`、`--insecure-skip-tls-verify`。未显式传入时回落到 `ETTB_*` 配置。公开 API 见 `etcdtoolbox api` / `embed api`。

## 工程结构

    bin/etcdtoolbox        入口
    lib/bootstrap.sh       基础层入口（embed / use_toolbox 引用这一层）
    lib/etcd.sh            领域 API（etcd_*）与连接参数接口
    lib/registry.sh        命令元数据（ettb_cmd）
    lib/app.sh             应用装配层
    lib/interactive.sh     交互菜单 + REPL
    commands/*.sh          子命令（文件末尾 ettb_cmd 注册）
    ext/                   扩展
    docs/llms.txt          离线 AI 参考
    tests/                 测试
    vendor/shellkit/       ShellKit 副本

## 命名约定

- 仓库 / 目录名: `etcd`（`otoolkit/etcd`）
- CLI: `etcdtoolbox`
- 产品名: `ETCDToolbox`
- 工程变量前缀: `ETTB_*`；命令注册: `ettb_cmd`；领域 API: `etcd_*`
- 数据目录: `~/.local/share/etcdtoolbox/`；profile: `~/.etcdtoolbox/`

## 开发

    make test        # 全部测试
    make lint        # shellcheck（装了才跑）
    make fmt         # shfmt 只检查不改
    make version     # 打印版本
    make completion  # 输出 bash 补全脚本

贡献前请先读 `AGENTS.md`。
