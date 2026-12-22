#!/usr/bin/env bash
#
# bootstrap.sh —— ETCDToolbox 基础层入口（给别人引用的唯一入口）。
# 只装配能力，不装配界面；公开 API（etcd_* / ettb_*）破坏性改动会升 ETTB_API_VERSION。

__ettb_self=${BASH_SOURCE[0]}
while [ -L "$__ettb_self" ]; do
  __ettb_linkdir=$(cd -P "$(dirname "$__ettb_self")" &>/dev/null && pwd)
  __ettb_self=$(readlink "$__ettb_self")
  case "$__ettb_self" in
    /*) ;;
    *) __ettb_self="$__ettb_linkdir/$__ettb_self" ;;
  esac
done
ETTB_ROOT="$(cd -P "$(dirname "$__ettb_self")/.." &>/dev/null && pwd)"
export ETTB_ROOT
unset __ettb_self __ettb_linkdir

ETTB_HOME="${ETTB_HOME:-$ETTB_ROOT}"
export ETTB_HOME

ETTB_API_VERSION=1
export ETTB_API_VERSION

. "$ETTB_ROOT/lib/find_shellkit.sh"
if ! load_shellkit "$ETTB_ROOT" "$ETTB_HOME"; then
  return 3 2>/dev/null || exit 3
fi

. "$ETTB_ROOT/lib/etcd.sh"
. "$ETTB_ROOT/lib/registry.sh"

if ! declare -F _t >/dev/null 2>&1; then
  _t() { printf '%s' "${1:-}"; }
fi
