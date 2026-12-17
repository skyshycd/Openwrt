#!/bin/bash
# ============================================================
# OpenWrt 25.12.6 / x86_64 自定义固件一键构建脚本
# 适用：Linux 或 WSL2（需 bash、git、make、gcc 依赖）
# 不建议在 N5100 本机跑（4 核编译 3~5 小时），建议用更强的机器或 CI
# ============================================================
set -euo pipefail

OPENWRT_BRANCH="openwrt-25.12"
SRC_DIR="${SRC_DIR:-$HOME/openwrt-25.12}"
JOBS="${JOBS:-4}"                       # N5100 用 2；16 核 runner 用 16
THIS_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "==> 源码目录: $SRC_DIR"
echo "==> 并行度: $JOBS"

# ---------- 1. 获取源码 ----------
if [ ! -d "$SRC_DIR/.git" ]; then
  echo "==> 克隆 OpenWrt $OPENWRT_BRANCH"
  # 上次失败可能留下空壳目录，先清掉，否则 git clone 会拒绝写入非空目录
  rm -rf "$SRC_DIR"
  git clone -b "$OPENWRT_BRANCH" --depth=1 https://github.com/openwrt/openwrt.git "$SRC_DIR"
fi
cd "$SRC_DIR"

# ---------- 2. 配 feeds ----------
echo "==> 配置 feeds"
cp "$THIS_DIR/feeds.conf" feeds.conf.default
# feeds 拉取是最常见的间歇性失败点（网络抖动），最多重试 3 次
feeds_ok=0
for attempt in 1 2 3; do
  if ./scripts/feeds update -a; then
    feeds_ok=1
    break
  fi
  echo "!! feeds update 第 $attempt 次失败，5 秒后重试..."
  sleep 5
done
[ "$feeds_ok" -eq 1 ] || { echo "!! feeds 更新连续 3 次失败，请检查网络后重跑"; exit 1; }
./scripts/feeds install -a

# ---------- 3. 应用 .config ----------
echo "==> 生成 .config"
make defconfig
cat "$THIS_DIR/config.fragment" >> .config
make defconfig          # 解析依赖，自动补 kmod

# 关键自检：make defconfig 对不存在的包名会"静默丢弃"，不报错。
# 这里逐一核对，任何一个没生效就立即终止，避免编出残缺固件而不自知。
echo "==> 校验必需软件包是否全部生效"
missing=""
for pkg in luci-app-openclash adguardhome luci-app-adguardhome tailscale \
           luci-app-tailscale-community ttyd luci-app-ttyd sqm-scripts \
           luci-app-sqm kmod-sched-cake kmod-tcp-bbr irqbalance \
           ppp-mod-pppoe luci-app-attendedsysupgrade; do
  grep -q "^CONFIG_PACKAGE_${pkg}=y" .config || missing="$missing $pkg"
done
if [ -n "$missing" ]; then
  echo "!! 以下软件包未进入 .config（包名可能有误或 feed 缺失）："
  for m in $missing; do echo "   - $m"; done
  echo "!! 请核对 config.fragment 后重新编译，已中止。"
  exit 1
fi
echo "   全部通过"

# ---------- 4. 植入 files/ 覆盖层 ----------
echo "==> 植入 files/ 预置文件"
rm -rf files
cp -r "$THIS_DIR/files" files
# Windows 复制会丢可执行位，必须补
chmod +x files/etc/rc.local
chmod +x files/etc/uci-defaults/98-network-init
chmod +x files/etc/uci-defaults/99-network-tuning

# ---------- 5. 下载源码包 ----------
echo "==> 预下载源码包（网络不稳时可重试）"
make download -j8 || make download -j1 V=s

# ---------- 6. 编译 ----------
echo "==> 开始编译（首次约 1~3 小时）"
make -j"$JOBS" V=s

# ---------- 7. 输出 ----------
echo "==> 构建完成，产物："
ls -lh bin/targets/x86/64/*combined-efi* 2>/dev/null || ls -lh bin/targets/x86/64/
echo
echo "刷机文件（物理机 UEFI）：openwrt-25.12.6-x86-64-generic-squashfs-combined-efi.img.gz"
