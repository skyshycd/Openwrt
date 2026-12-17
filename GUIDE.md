# 保姆级操作手册：从推代码到刷机完成

> 这份只讲「手怎么动」，每一步都是照抄即可的命令。
> 想知道「为什么这么编」看同目录的 README.md。
>
> 全程分 5 个阶段：**建仓库 → 推代码 → 云端编译 → 刷机 → 首次配置**。
> 预计总耗时：你操作 15 分钟 + 等编译 2~3.5 小时。

---

# 阶段一：在 GitHub 建一个空仓库（3 分钟）

## 1.1 新建仓库

1. 浏览器打开 https://github.com/new
2. 按下面填写：

| 字段 | 填什么 |
|---|---|
| Repository name | `openwrt-build`（名字随意，下面命令里对应改） |
| Owner | 你自己的账号（`skyshycd`） |
| **Visibility** | **选 Public** |

> **为什么必须 Public**：Public 仓库的 GitHub Actions 完全免费、不限时长。
> Private 仓库每月只有有限的免费分钟数，编一次 3 小时就可能耗光。
> 这个仓库里没有任何隐私内容（账号密码故意没写进固件），Public 是安全的。

3. **不要**勾选 "Add a README file"、不要勾 .gitignore、不要加 License
   （必须是**完全空**的仓库，否则下面 push 会冲突）
4. 点 **Create repository**
5. 建好后页面会显示一个地址，形如：
   `https://github.com/skyshycd/openwrt-build.git`
   **复制它，下一阶段要用。**

---

# 阶段二：把构建包推上去（5 分钟）

## 2.1 打开终端

在构建包目录上右键 → **Open Git Bash here**（或者开 Git Bash 后 `cd` 过去）。

下面所有命令都在**这个目录**里执行：
```
D:/Users/14668/WorkBuddy/spaces/2026_12_12_11-38-21/openwrt-x86-build
```

## 2.2 初始化仓库并提交

逐行复制执行（一行一回车）：

```bash
git init -b main
```
> 做了什么：把这个文件夹变成 git 仓库，主分支命名为 main。
> `git version 2.55` 支持这个写法，不会报错。

```bash
git add -A
```
> 做了什么：把所有文件加入暂存区。`.gitattributes` 会保证脚本文件用 LF 换行，
> 避免推上去后 Linux 报 `bad interpreter`。

```bash
git commit -m "OpenWrt 25.12.6 自编译构建包"
```
> 做了什么：存一个版本快照。

## 2.3 关联远程仓库并推送

把下面 `<仓库地址>` 换成你在 1.1 复制的那个地址，整行执行：

```bash
git remote add origin https://github.com/skyshycd/openwrt-build.git
```

然后推送：

```bash
git push -u origin main
```

**第一次推送会弹窗要你登录 GitHub**（Git Credential Manager 窗口）。
用浏览器登录授权即可，之后会记住，不用再登。

**验证**：刷新 GitHub 仓库页面，应该能看到 `build.sh`、`README.md`、`.github/` 等文件。

> **如果 push 报错 "Authentication failed"**：
> GitHub 已不支持账号密码推送，需要用 Token 或 SSH。
> 最快的方法：GitHub → 右上角头像 → Settings → Developer settings →
> Personal access tokens → Tokens (classic) → Generate new token →
> 勾 `repo` 权限 → 生成后复制，弹窗登录时把它当密码填。

---

# 阶段三：云端编译（点一下，等 2~3.5 小时）

## 3.1 启动编译

1. 打开你的仓库页面
2. 点顶部的 **Actions** 标签页
3. 左侧列表点 **Build OpenWrt**（这是工作流名字）
4. 右侧出现一行蓝底提示 *"This workflow has a workflow_dispatch event trigger."*，
   右边有个 **Run workflow** 下拉按钮，点开
5. 保持默认（Branch: main），点绿色 **Run workflow** 按钮

## 3.2 看进度

几秒后列表出现新的运行记录，点进去能看到实时日志。

正常情况会依次走完这几个步骤（每步前面有勾）：

```
✓ Checkout build kit
✓ Free disk space              ← 约 1 分钟
✓ Install build dependencies   ← 约 1~2 分钟
✓ Cache ccache                 ← 几秒
▸ Run build script             ← 这里最久，2~3 小时（黄色转圈中）
✓ Upload firmware artifact
```

**`Run build script` 阶段在干什么**（点开可以看滚动日志）：

| 日志里出现 | 对应阶段 | 大概耗时 |
|---|---|---|
| `克隆 OpenWrt` | 拉源码 | 1 分钟 |
| `配置 feeds` | 拉 5 个软件源定义 | 2~5 分钟 |
| `生成 .config` | 依赖求解 | 1 分钟 |
| `校验必需软件包是否全部生效` | 自检 15 个关键包 | 几秒，看到「全部通过」 |
| `预下载源码包` | 下载所有 tarball | 10~20 分钟 |
| `开始编译` | 工具链→内核→软件包→镜像 | 1.5~3 小时 |
| `构建完成，产物：` | 结束 | — |

## 3.3 下载产物

看到 `Upload firmware artifact` 打勾后：

1. 回到这次运行的**总览页**（点左上角运行名字）
2. 页面最底部 **Artifacts** 区域，点 **openwrt-25.12.6-x86-64-combined-efi**
3. 下载得到一个 `.zip`，解压后里面是：
   ```
   openwrt-25.12.6-x86-64-generic-squashfs-combined-efi.img.gz   ← 刷机用这个
   sha256sums                                                    ← 校验用
   ```

> 产物只保留 **14 天**，过期了重新 Run workflow 即可（有缓存，会快很多）。

## 3.4 如果失败了

点开红色的步骤看最后几十行日志，对照下表：

| 日志关键词 | 原因 | 怎么办 |
|---|---|---|
| `feeds update 第 N 次失败` | 网络抖动 | 直接点 **Re-run all jobs**，脚本已内置 3 次重试 |
| `以下软件包未进入 .config` | 上游包改名了 | 把列出的包名发给我，我改 config.fragment |
| `No space left on device` | 磁盘满 | 重跑（工作流已自动清理） |
| `Error: The operation was canceled` | 超过 6 小时 | 重跑；连续超时告诉我，改用 WSL2 本地编 |
| 其它看不懂的 | — | 复制最后 50 行发给我 |

---

# 阶段四：刷机（10 分钟）

> ⚠️ **这一步会清空路由器上的所有现有配置**（OpenClash 订阅、AdGuardHome 规则、
> Tailscale 登录全没了）。这是刻意的——跨大版本保留旧配置正是你上次 404 的成因。
> 刷之前请确认你有：PPPoE 账号密码、OpenClash 订阅地址、Tailscale 账号。

## 4.1 备份现有配置（以防万一）

```bash
ssh root@192.168.2.1 "sysupgrade -b /tmp/backup-old.tar.gz"
scp root@192.168.2.1:/tmp/backup-old.tar.gz ./
```

> 做了什么：在路由器上打一个配置备份包，再下载到本机当前目录。
> **这个备份只用于事后查参考（看旧配置里填了什么），不要用它恢复**——
> 恢复旧配置等于把 404 的隐患原样搬回来。

## 4.2 上传固件到路由器

把下面 `<下载目录>` 换成你解压 zip 的路径：

```bash
scp "<下载目录>/openwrt-25.12.6-x86-64-generic-squashfs-combined-efi.img.gz" root@192.168.2.1:/tmp/
```

## 4.3 刷写（不保留配置）

```bash
ssh root@192.168.2.1 "sysupgrade -n /tmp/openwrt-25.12.6-x86-64-generic-squashfs-combined-efi.img.gz"
```

> **`-n` 的意思是「不保留配置」**，这一步不能省。
> 执行后路由器会自动重启，大约 1~2 分钟。SSH 会断开，这是正常的。

## 4.4 等待重启

- 路由器重启期间**不要断电**
- 大约 90 秒后，你的电脑应该能重新拿到 `192.168.2.x` 的 IP
- 如果电脑没自动拿到 IP：把网线拔插一下，或在电脑上禁用再启用网卡

> **网线插哪个口**：固件首次启动会自动把「第一个物理网卡」设为 LAN。
> 如果 192.168.2.1 打不开，把网线换到另一个网口再试（最多试两个口）。

## 4.5 确认刷机成功

浏览器打开 `http://192.168.2.1`，应该看到 OpenWrt 的登录页（默认无密码，直接点 Login）。

能看到登录页 = 刷机成功。打开 **Status → Overview**，版本应该显示 `25.12.6`。

---

# 阶段五：首次配置（15 分钟）

按顺序做，顺序不能乱（网络先通，再装代理，最后 DNS）。

## 5.1 先跑一遍验证脚本（确认编译期配置都生效了）

```bash
scp "D:/Users/14668/WorkBuddy/spaces/2026_12_12_11-38-21/openwrt-x86-build/verify.sh" root@192.168.2.1:/tmp/
ssh root@192.168.2.1 "sh /tmp/verify.sh"
```

**重点核对这几行**（其它行是参考信息）：

| 输出项 | 正确值 | 不对说明什么 |
|---|---|---|
| `LAN 地址:` | `192.168.2.1` | 编译期改网段没生效 |
| `WAN 协议:` | `pppoe` | PPPoE 包没编进去 |
| `aes` | 有输出 | AES-NI 不可用，OpenClash 会慢 |
| `tcp_congestion_control =` | `bbr` | BBR 没生效 |
| `nf_conntrack_max` | `262144` | 内核参数没应用 |

## 5.2 设置 root 密码（安全第一）

浏览器 → **System → Administration**：

- **Password**：设一个强密码（这是路由器的 SSH 和后台密码，必须设）
- 下面 **SSH Access** 里，可以顺手把 SSH 端口改掉（可选，但建议改）

点 **Save & Apply**。

## 5.3 填 PPPoE 账号密码（让网先通）

浏览器 → **Network → Interfaces**：

1. 找到 **wan** 这一行，点右边 **Edit**
2. **Protocol** 确认是 `PPPoE`
3. **PAP/CHAP username**：填宽带账号
4. **PAP/CHAP password**：填宽带密码
5. 点 **Save**
6. 再点 **wan6** 那一行 **Edit**，确认 Protocol 是 `DHCPv6 client`，点 **Save**
   （device 不用管，它内部跟随 wan，LuCI 里显示方式可能不同）
7. 页面右下角点 **Save & Apply**

**验证**：回到 Interfaces 页面，等 10~30 秒，**wan** 应该显示获取到的 IP 地址（不是 `!` 红色标记）。
wan6 也应该拿到一个 `240e:` 或 `2409:` 开头的 IPv6 地址。

> **顺手核对一下 IPv6 的绑定是否正确**（这是编译期配置里最容易出错的点）：
> ```bash
> ssh root@192.168.2.1 "uci get network.wan6.device"
> ```
> 必须输出 `@wan`。如果输出的是 `eth1` 或其它网卡名，说明首次启动脚本没跑成功，
> 把这个输出发给我。

> **拨不上号排查**：
> `ssh root@192.168.2.1 "logread | grep pppd"`
> 看到 `PAP authentication failed` = 账号密码错；
> 看到 `Timeout waiting for PADO packets` = 光猫没桥接，或 VLAN 没配（部分地区要填 VLAN ID）。

## 5.4 配置 OpenClash

浏览器 → 顶部菜单 **Services → OpenClash**：

1. **订阅设置** 标签 → 添加订阅：
   - **订阅地址**：填你的机场订阅 URL
   - 点 **保存配置**
2. 回到 **运行状态** 标签 → 点 **启动 OpenClash**
3. 等状态变成「运行中」

**验证**：电脑浏览器访问 `https://www.google.com`，能打开即成功。

> **重要**：OpenClash 里的 **「IPv6 相关」设置保持关闭**（固件已默认关了），
> 否则 v6 流量和分流会打架。

## 5.5 配置 AdGuardHome（DNS 去广告）

### 第一步：初始化

浏览器打开 `http://192.168.2.1:3000`，按向导走：

1. **端口设置**：保持 `3000`（这是管理页面端口，先别动）
2. **DNS 服务器端口**：**改成 `5353`**（关键！53 现在被 dnsmasq 占着）
3. 设置 AdGuardHome 的管理用户名密码
4. 完成

### 第二步：让 dnsmasq 把 DNS 请求转给 AdGuardHome

浏览器回到 OpenWrt → **Network → DHCP and DNS**：

1. **DNS forwardings** 区域，填 `127.0.0.1#5353`
2. 点 **Save & Apply**

### 第三步：验证

```bash
ssh root@192.168.2.1 "nslookup www.baidu.com 127.0.0.1"
```
能返回 IP 即 DNS 链路通。然后浏览器访问 `http://192.168.2.1:3000`，
**Dashboard** 里应该能看到查询计数在增长。

> **为什么这么绕**：AdGuardHome 直接抢 53 端口会和 dnsmasq 冲突，
> 让它俩各占一个端口、dnsmasq 转发给 AdGuardHome，是最稳的共存方式。
> 好处是 AdGuardHome 的查询日志和拦截统计全都能用。

## 5.6 配置 Tailscale（远程回家）

浏览器 → **Services → Tailscale**：

1. 勾选 **Enabled**
2. 填 **Auth Key**（在 https://login.tailscale.com/admin/settings/keys 生成）
3. 点 **Save & Apply**

**验证**：手机装 Tailscale App，用同一账号登录，应该能直接访问 `192.168.2.1`。

> 不填 Auth Key 也行，但要 SSH 上去执行 `tailscale up` 拿一个登录链接手动点。
> 填了 Key 就是全自动，推荐。

## 5.7 收尾检查

再做一遍 **5.1** 的验证脚本，这次确认：

- **7. 关键服务状态** 里，`sqm`、`openclash`、`adguardhome`、`tailscale`、`ttyd`、`irqbalance` 都是 `running`
- **4. SQM / CAKE** 里，`tc` 命令能看到 `cake` 字样

全部正常，收工。

---

# 附：日常维护

## 以后怎么改配置

改构建包里对应文件 → `git add -A && git commit -m "说明" && git push` →
Actions 里重新 Run workflow → 刷机。**但是**，日常小配置（改订阅、改防火墙规则）
直接在 LuCI 网页上改就行，不需要重新编译。只有「换软件包」才需要重编。

## 以后怎么升级小版本

25.12 自带 ASU（Attended Sysupgrade），不需要重新编译：

浏览器 → **System → Attended Sysupgrade** → 点 **Search for upgrade** →
有新版本就会列出，勾 **Keep configuration** → 点升级。

> 这是**小版本**升级（25.12.6 → 25.12.7）。跨大版本（25.12 → 26.xx）还是得重编+不保留配置。

## 编译产物在哪

GitHub 仓库 → Actions → 点最近一次成功的运行 → 页面底部 **Artifacts**。
保留 14 天，过期重跑。

## 出问题了怎么回滚

路由器刷坏了连不上：

1. 接显示器 + 键盘到路由器
2. 开机时按 `Shift` 或 `E`（看屏幕提示）进 GRUB，选 **failsafe**
3. 或者直接重刷一次固件（重新走阶段四）
