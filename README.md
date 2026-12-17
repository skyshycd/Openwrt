# OpenWrt 25.12.6 自编译保姆级教程（N5100 / x86_64 / 物理机 UEFI / PPPoE）

> **只想动手、不想看原理？直接看同目录的 [GUIDE.md](GUIDE.md)**——
> 从建仓库到刷机完成的逐步操作手册，命令全部可照抄。
>
> 本文分两部分：**第一部分讲原理**（编译到底做了什么、网段为什么能在编译时改），
> **第二部分讲操作**（从零到刷机的每一步，附失败排查）。

---

# 第一部分：编译到底做了什么

## 1. OpenWrt 不是"装软件"，是"造一个完整系统"

普通 Linux 是「装好系统 → 用包管理器装软件」。OpenWrt 反过来：
**它把内核、C 库、驱动、每个软件都从源码交叉编译一遍，最后打成一个只读镜像。**

所以「编译 OpenWrt」≈ 从零构建一个嵌入式 Linux 发行版。这也是为什么它慢（1~3 小时），
而 `opkg/apk install` 只要几秒——前者造轮子，后者装轮子。

## 2. 编译的五个阶段（按实际执行顺序）

```
① 工具链 toolchain
   编译出 x86_64 版本的 gcc / binutils / musl libc
   ↓（后面所有东西都用这套工具链编，保证 ABI 一致）
② 内核 linux
   用工具链编出 bzImage（6.12.71）+ 内核模块（kmod-*）
   ↓
③ 软件包 package
   按 Makefile 里声明的依赖顺序，把每个包编译成 .apk（25.12 用 apk）
   这一步会读 feeds/ 里的包定义 + 下载源码 tarball
   ↓
④ 根文件系统 rootfs
   把所有 .apk 解包、合并成一个目录树 build_dir/target-*/root-x86/
   再把你的 files/ 覆盖层叠上去
   ↓
⑤ 镜像 image
   用 image.mk 生成磁盘镜像：
   [ GRUB 引导 ] + [ 内核 ] + [ squashfs 只读根 ] + [ ext4 可写分区 ]
   产出 .img.gz
```

**关键理解**：
- **squashfs** 是只读的根文件系统（压缩，省空间、防误删）
- **ext4 分区**（overlay）是可写的，你改的所有配置都写在这里
- 两者叠加 = 你看到的完整系统；「恢复出厂」= 清空 overlay，squashfs 不变
- 这也解释了为什么固件刷坏了还能救：squashfs 是只读的，不会被打坏

## 3. feeds 是什么

`feeds` 就是「软件包仓库的索引」。OpenWrt 主仓库只放最核心的东西，
LuCI 界面、大部分软件都在独立的 feed 仓库里。

```
./scripts/feeds update -a    # 把各 feed 的包定义（Makefile）拉到 feeds/ 目录
./scripts/feeds install -a   # 把这些包"链接"进 package/feeds/，让 menuconfig 能看到
```

**不装 feeds 会怎样**：menuconfig 里只有几十个基础包，找不到 luci-app-openclash。

## 4. files/ 覆盖层 —— 回答"网段能不能在编译时改"

**能，而且这是标准做法。**

固件里每个默认配置文件都来自源码树的某个位置，例如：
```
package/base-files/files/etc/config/network   ← 默认 192.168.1.1 就来自这里
```

OpenWrt 构建时会把源码根目录下的 `files/` 目录整个复制到 rootfs 的最上层，
**覆盖同名文件**。所以：

```
files/etc/config/network  ← 你放这里，编译出的固件默认就是 192.168.2.1
```

三种改法的对比：

| 改法 | 位置 | 影响范围 | 推荐度 |
|---|---|---|---|
| **overlay 覆盖** | `files/etc/config/network` | 只影响你的固件 | ★★★★★ |
| 改源码默认值 | `package/base-files/files/etc/config/network` | 影响所有 target/profile | ★★（不推荐，污染源码） |
| 首次启动脚本改 | `files/etc/uci-defaults/xxx` | 只影响你的固件，但启动后才生效 | ★★★（适合动态逻辑） |

**本构建包采用的是第 1 种**（`files/etc/config/network` 直接写死 192.168.2.1），
外加一个 `98-network-init` 脚本做动态修正（因为 x86 网卡名可能是 eth0 也可能是 enp3s0）。

### 为什么网卡名要动态修正

不同固件/内核版本对网卡命名不同：
- 官方 x86 镜像：通常 `eth0` / `eth1`
- 部分定制固件（含你现在的 eSir）：`enp3s0` / `enp4s0`（按 PCI 位置命名）

预置配置写死 `eth0`，如果实际是 `enp3s0` 就会失联。
所以 `98-network-init` 在首次启动时扫描 `/sys/class/net/`，
把第一个物理网卡绑 LAN、第二个绑 WAN，再 `uci commit`。

> 依据：`/sys/class/net/*/device` 存在 = 物理网卡；虚拟接口（br-/ppp-/tailscale 等）没有这个目录。

## 5. 为什么必须 `make defconfig`

`.config` 里写 `CONFIG_PACKAGE_kmod-tun=y` 只是「我要它」，
但 kmod 还依赖内核版本、架构等一堆隐藏符号。

`make defconfig` 做的就是**依赖求解**：补齐所有被依赖的符号，剔除冲突项。
所以流程永远是「追加片段 → `make defconfig` → 编译」，**不要手改依赖项**。

## 6. 产物长什么样

```
bin/targets/x86/64/
├── openwrt-25.12.6-x86-64-generic-squashfs-combined-efi.img.gz   ← 刷这个（UEFI）
├── ...-combined.img.gz                                            ← BIOS legacy 用
├── ...rootfs.tar.gz                                               ← 只换根文件系统时用
└── packages/                                                       ← 所有 .apk
```

`combined-efi` = 含分区表 + GRUB EFI 引导 + 内核 + squashfs + overlay 的整盘镜像。

---

# 第二部分：保姆级操作

## 步骤 0：准备编译环境

**三种方式任选其一**（推荐第 3 种，最省心）：

| 方式 | 适合谁 | 耗时 | 备注 |
|---|---|---|---|
| 本机 WSL2 | 有 Windows + 想本地折腾 | 2~4 小时 | 要自己装依赖，占本机资源 |
| 另一台 Linux | 手头有闲置 Linux 机 | 1~3 小时 | 同上 |
| **GitHub Actions** | **不想装环境的（推荐）** | 2~3.5 小时 | 点一下按钮，编好下载；公共仓库免费 |

### 方式 C：GitHub Actions（推荐）

构建包已自带工作流 `.github/workflows/build-openwrt.yml`，操作只需 4 步：

```bash
# 1. 在 GitHub 新建一个仓库（Public 免费；Private 也能用，有每月免费额度）
# 2. 把整个 openwrt-x86-build/ 目录推上去（必须保留 .github/ 目录结构）
cd openwrt-x86-build
git init && git add -A && git commit -m "openwrt build kit"
git remote add origin https://github.com/<你的用户名>/<仓库名>.git
git push -u origin main

# 3. 打开仓库页面 → Actions → 左侧 "Build OpenWrt" → 右侧 "Run workflow"
# 4. 等 2~3.5 小时，运行完成后页面底部 Artifacts 下载 img.gz
```

**做了什么**：GitHub 的服务器帮你跑 `build.sh`，全程不需要你本机装任何东西。

**注意**：
- 工作流默认**手动触发**（workflow_dispatch），不会每次 push 都自动烧机时
- 产物保留 14 天，过期需重新跑
- 若运行中途失败，Actions 页面展开红色步骤可看完整日志，常见都是 feeds 网络抖动，直接 Re-run 即可

### 方式 A/B：本机编译装依赖

**硬件要求**：x86_64 机器，磁盘 ≥30GB，内存 ≥4GB。
> N5100 本机也能编，但要 3~5 小时且全程卡顿。建议用另一台电脑 / WSL2 / GitHub Actions。

**系统**：Ubuntu 22.04/24.04 或 Debian 12（WSL2 亦可）。

**装依赖**（Ubuntu 22.04 / 24.04 / Debian 12 通用，已按 25.12 构建要求更新）：
```bash
sudo apt update
sudo apt install -y build-essential clang flex bison g++ gawk \
  gcc-multilib g++-multilib gettext git libncurses-dev libssl-dev \
  libelf-dev libbsd-dev liblzma-dev pkg-config swig \
  python3-dev python3-setuptools rsync subversion unzip zlib1g-dev \
  file wget bc ccache zstd
```

> 注意：`python3-distutils` 在 Ubuntu 24.04 已移除，**不要**照旧教程装它，
> 否则 apt 会报 "Unable to locate package" 直接中断整个安装命令。

**验证**：`gcc --version` 有输出即可。

## 步骤 1：拿源码 + 构建包

```bash
# 源码（约 200MB，浅克隆）
git clone -b openwrt-25.12 --depth=1 https://github.com/openwrt/openwrt.git
cd openwrt

# 把本构建包放到源码同级目录，方便引用
# 假设构建包在 ~/openwrt-x86-build
export BUILD_KIT=~/openwrt-x86-build
```

**做了什么**：取到 `openwrt-25.12` 分支的构建框架（不含软件源码，源码在编译时按需下载）。

## 步骤 2：配置 feeds

```bash
cp $BUILD_KIT/feeds.conf feeds.conf.default
./scripts/feeds update -a
./scripts/feeds install -a
```

**做了什么**：
- `update -a`：把 packages/luci/routing/openclash 五个仓库的包定义拉到 `feeds/`
- `install -a`：把包链接进 `package/feeds/`，让下一步的 menuconfig 能看到它们

**失败排查**：若某个 feed 拉取失败（网络问题），重跑 `./scripts/feeds update <名字>` 即可。

## 步骤 3：生成 .config

```bash
make defconfig
cat $BUILD_KIT/config.fragment >> .config
make defconfig
```

**做了什么**：
1. 第一次 `defconfig`：生成 x86/64 的默认配置
2. 追加片段：声明你要的包（openclash、adguardhome、sqm…）
3. 第二次 `defconfig`：解析依赖，自动补上所有 kmod 和间接依赖

**验证**：
```bash
grep -E 'CONFIG_PACKAGE_(luci-app-openclash|sqm-scripts|tailscale)=' .config
# 三个都应为 =y
```

## 步骤 4：植入 files/ 覆盖层（网段在这里改）

```bash
rm -rf files
cp -r $BUILD_KIT/files files
chmod +x files/etc/rc.local
chmod +x files/etc/uci-defaults/98-network-init
chmod +x files/etc/uci-defaults/99-network-tuning
```

**做了什么**：把预置配置放进源码根目录的 `files/`，构建时会覆盖到 rootfs。

**本构建包预置了什么**：

| 文件 | 作用 |
|---|---|
| `files/etc/config/network` | LAN 改 192.168.2.1/24；WAN 用 PPPoE（账号留空）；wan6 请求 /60 |
| `files/etc/config/sqm` | 上行 CAKE 45M，下行不 shaping |
| `files/etc/sysctl.d/99-network.conf` | conntrack 扩容、BBR、缓冲调优 |
| `files/etc/rc.local` | CPU 锁 performance |
| `files/etc/uci-defaults/98-network-init` | 按实际网卡名修正 LAN/WAN |
| `files/etc/uci-defaults/99-network-tuning` | 首次启动应用 sysctl + 启动 SQM |

**验证**：
```bash
grep ipaddr files/etc/config/network
# 应显示 192.168.2.1
```

## 步骤 5：编译

```bash
# 先下源码包（可中断重试）
make download -j8

# 编译（N5100 用 -j2，16 核机器用 -j16）
make -j2 V=s
```

**做了什么**：完整走完第一部分的五个阶段。
**耗时**：首次 1~3 小时（看 CPU）；二次增量编译通常 10~30 分钟。

**失败排查**：
- 报错 `Package xxx is missing dependencies` → `.config` 漏了依赖，回到步骤 3 补
- 报错下载失败 → 重跑 `make download -j1 V=s`，看具体哪个 URL
- 内存不足被 OOM kill → 降 `-j`，或加 swap
- OpenClash 相关报错 → 见文末「常见问题」

## 步骤 6：取产物

```bash
ls -lh bin/targets/x86/64/*combined-efi.img.gz
```

这就是刷机文件。

## 步骤 7：刷机（物理机 UEFI）

**先备份现有配置**（重要）：
```bash
ssh root@192.168.2.1 'sysupgrade -b /tmp/backup.tar.gz'
scp root@192.168.2.1:/tmp/backup.tar.gz ./backup-old.tar.gz
```

**刷写**（二选一）：

```bash
# 方式 A：Web 后台
#   系统 → 备份/刷写固件 → 选择 img.gz → 取消勾选「保留配置」→ 刷写

# 方式 B：命令行
scp bin/targets/x86/64/openwrt-25.12.6-*.img.gz root@192.168.2.1:/tmp/
ssh root@192.168.2.1 'sysupgrade -n /tmp/openwrt-25.12.6-*.img.gz'
```

> `-n` = 不保留配置。跨大版本（24.10 → 25.12）**必须不保留**，
> 否则旧配置里的 fw4 不兼容项、旧插件残留会原样带过来——这正是你上次 404 的成因之一。

## 步骤 8：首次启动配置

刷完机后：

1. **网线接到 LAN 口**，浏览器访问 `http://192.168.2.1`
   （若打不开：说明网卡绑定反了，把网线换到另一个网口再试）
2. 登录（默认无密码，直接进）
3. **网络 → 接口 → WAN → 修改**：填 PPPoE 账号密码，保存应用
4. 确认拨号成功（WAN 显示获取到 IP）
5. **设置 root 密码**：系统 → 管理权

## 步骤 9：验证

```bash
scp $BUILD_KIT/verify.sh root@192.168.2.1:/tmp/
ssh root@192.168.2.1 'sh /tmp/verify.sh'
```

重点看：
- `LAN 地址: 192.168.2.1` ✅ 编译期改网段生效
- `WAN 设备: enp3s0`（或 eth1）✅ 自动识别生效
- `grep aes /proc/cpuinfo` 有输出 ✅ AES-NI 可用
- `tc show dev pppoe-wan` 出现 `cake` ✅ SQM 生效
- `tcp_congestion_control = bbr` ✅

---

# 第三部分：常见问题

## Q1：OpenClash 编译失败 / menuconfig 里找不到
- 确认 `./scripts/feeds install -a` 的输出里有 `luci-app-openclash`
- 确认 `grep openclash .config` 有 `=y`
- 兜底方案：先刷不含 openclash 的固件，再 `apk add --allow-untrusted luci-app-openclash-0.48.002.apk`

## Q2：刷完连不上 192.168.2.1
- 换一个网口插（LAN/WAN 绑定可能反了）
- 或接显示器 + 键盘，登录 tty 执行 `uci show network` 检查
- 紧急恢复：开机按住 reset 进 failsafe（默认 192.168.1.1）

## Q3：PPPoE 拨不上号
- `logread | grep pppd` 看具体错误
- 常见：账号密码错、VLAN 需要（部分地区光猫桥接要 802.1q，需在 WAN 里设 VLAN ID）
- 确认 `ppp-mod-pppoe` 已编入：`opkg list-installed | grep pppoe`

## Q4：AdGuardHome 和 dnsmasq 抢 53 端口
安装后二选一：
- **方案 A**：dnsmasq 改 5353，AdGuardHome 用 53，上游填 `127.0.0.1#5353`
- **方案 B**：AdGuardHome 改 5353，dnsmasq 保持 53，上游填 `127.0.0.1#5353`

推荐 A（AdGuardHome 直接对外，能用它的查询日志和拦截统计）。

## Q5：以后怎么升级
25.12 自带 ASU：
```bash
owut upgrade     # 按当前已装包重建镜像，保留配置
```

## Q6：SQM 开了但延迟没改善
- 检查是否误开了 **flow offloading**（网络 → 防火墙 → 软件流量分载）——两者互斥
- 检查 `tc qdisc show dev pppoe-wan` 是否真的是 cake
- `upload` 别填满，45000 是 50M 的 90%，填太高反而更差

## Q7：GitHub Actions 跑到一半失败了

看 Actions 页面红色步骤的日志，按关键词对号入座：

| 日志关键词 | 原因 | 处理 |
|---|---|---|
| `feeds update` 失败 | GitHub 到 OpenClash 仓库网络抖动 | 直接 **Re-run**，脚本已内置 3 次重试 |
| `以下软件包未进入 .config` | 包名在上游改名了 | 核对 `config.fragment`，去掉或改名 |
| `No space left on device` | 磁盘满（罕见） | 工作流已自动清理；重跑即可 |
| 超过 6 小时被杀 | runner 异常 | 重跑；连续超时考虑改用 WSL2 |

## Q8：怎么确认产物是我要的那个

下载后校验一下（Artifacts 里附带 `sha256sums`）：
```bash
sha256sum -c sha256sums 2>/dev/null || sha256sum openwrt-25.12.6-*.img.gz
```
文件名含 `generic-squashfs-combined-efi` 即为物理机 UEFI 用的那个。
