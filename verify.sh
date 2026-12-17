#!/bin/sh
# 刷完机后执行，验证配置是否真正生效
# 用法：ssh root@192.168.2.1 'sh /tmp/verify.sh'

echo "========== 1. 版本与内核 =========="
. /etc/openwrt_release
echo "发行版: $DISTRIB_DESCRIPTION"
uname -r

echo
echo "========== 2. 网卡与网段 =========="
echo "物理网卡:"
for d in /sys/class/net/*; do
    n=$(basename "$d")
    [ -e "$d/device" ] && echo "  $n"
done
echo "LAN 地址: $(uci -q get network.lan.ipaddr)"
echo "WAN 设备: $(uci -q get network.wan.device)"
echo "WAN 协议: $(uci -q get network.wan.proto)"

echo
echo "========== 3. AES-NI（影响 OpenClash 加解密性能）=========="
grep -o 'aes' /proc/cpuinfo | head -1 || echo "!! CPU 未识别到 AES-NI"

echo
echo "========== 4. SQM / CAKE =========="
tc -s qdisc show dev pppoe-wan 2>/dev/null | head -5 || echo "!! 未找到 pppoe-wan（可能还没拨号成功）"
echo "---"
uci show sqm 2>/dev/null | grep -E 'upload|download|qdisc|overhead|mtu'

echo
echo "========== 5. BBR =========="
sysctl net.ipv4.tcp_congestion_control
sysctl net.core.default_qdisc

echo
echo "========== 6. conntrack 容量 =========="
sysctl net.netfilter.nf_conntrack_max
echo "当前连接数:"
cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null

echo
echo "========== 7. 关键服务状态 =========="
for svc in sqm openclash adguardhome tailscale ttyd irqbalance; do
  if [ -x /etc/init.d/$svc ]; then
    printf "%-12s " "$svc"
    /etc/init.d/$svc status 2>/dev/null | head -1 || echo "unknown"
  fi
done

echo
echo "========== 8. 负载与内存 =========="
uptime
free -m
