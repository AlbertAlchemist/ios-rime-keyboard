# 用 Tailscale + Loon 让 SideStore 自动续签

免费 Apple ID 签的 App 七天就过期。[SideStore](https://github.com/SideStore/SideStore) 能在手机上自己续签，但它要经过一个“绕回手机自己”的网络通路，通常得开它专用的 VPN。iPhone 同时只能开一个 VPN，平时一直开着 Loon 的话，两者就冲突了。

这里的办法是：Loon 一直开着，由 Loon 里的 Tailscale 节点把那一小段流量送到自己的服务器，服务器再原样转回手机。之后续签不用电脑，也不用切换 VPN。

## 原理

```
SideStore ──发往 10.7.0.1──▶ Loon ──Tailscale──▶ 自己的服务器
                                                    │ 改写地址
手机上的安装服务 ◀──放行 49152–65535── Loon ◀──Tailscale──┘
```

- iOS 的安装服务不理会来自手机自己的连接，但接受“看起来来自别处”的连接。`10.7.0.1` 就是 SideStore 用的那个“别处”。
- 服务器向 Tailscale 声明自己能到 `10.7.0.1/32`，收到后把目标改回手机的 Tailscale 地址，来源改成服务器自己。
- 只有 `10.7.0.1` 这一个地址走服务器，其他上网流量不受影响。续签内容在 Tailscale 里是端到端加密的，服务器只做转发，但它是通路的一环，所以要用自己的机器。

## 要准备的

- Loon 3.5.5 或更新（要用到节点的 `peer-passthrough-ports`）
- 一台装得了 Tailscale 的 Linux 服务器，在哪里都行
- 免费的 Tailscale 账号
- 手机上已经装好 SideStore。第一次安装需要电脑，可以用 [iloader](https://github.com/nab138/iloader)

## 步骤

下面的 `100.x.x.x` 是 Loon 里 Tailscale 节点的地址，`100.y.y.y` 是服务器的。

### 1. 服务器

```sh
# 按 https://tailscale.com/download 装好 Tailscale 后
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-tailscale.conf
sudo sysctl -p /etc/sysctl.d/99-tailscale.conf
sudo tailscale up --advertise-routes=10.7.0.1/32 --advertise-tags=tag:loopback
```

把 [`rules.nft`](auto-renew/rules.nft) 里的两个地址改成自己的，放到 `/etc/phone-loopback/`，再装上 [`phone-loopback.service`](auto-renew/phone-loopback.service)：

```sh
sudo mkdir -p /etc/phone-loopback
sudo cp rules.nft /etc/phone-loopback/
sudo cp phone-loopback.service /etc/systemd/system/
sudo nft -c -f /etc/phone-loopback/rules.nft && sudo systemctl enable --now phone-loopback
```

规则只新建自己的两张表，停用服务就会删掉，不动服务器原有的防火墙。

### 2. Tailscale 后台

1. 在 Access controls 里参考 [`tailscale-policy.hujson`](auto-renew/tailscale-policy.hujson) 加上标签和权限。标签要先加好，上一步的 `--advertise-tags` 才能用。
2. 批准服务器声明的 `10.7.0.1/32`。
3. 关掉服务器和手机节点的密钥过期，不然几个月后会断。

### 3. Loon

1. 加一个 Tailscale 节点，名字叫 `Tailscale`，参数里要有：
   `accept-routes=true, allow-inbound=true, peer-passthrough-ports="49152-65535"`
2. 导入插件 [`SideStoreRenew.lpx`](auto-renew/SideStoreRenew.lpx)，它把 `10.7.0.1` 交给这个节点。
3. 重启一次 Loon 的 VPN。换配置后要确认插件还开着。

在服务器上可以先测通路，能连上就说明 Loon 放行了：

```sh
nc -vz 100.x.x.x 49152
```

### 4. 自动续签

在「快捷指令」里建一个每天运行的自动化，选“立即运行”，操作选 SideStore 的 **Refresh All Apps**。每次签名管七天，每天续一次的话，偶尔漏掉几天也没关系。

## 注意

- 续签时手机要连着 Wi-Fi、开着 Loon，只用流量不行。
- 开着 Loon 时，官方 SideStore 可能误判成没有 Wi-Fi；近期免费 Apple ID 登录也出过错（-20970）。本仓库的 [`sidestore` 分支](https://github.com/AlbertAlchemist/ios-rime-keyboard/tree/sidestore)放了这两处的补丁和云端编译脚本，上游修好后就不需要了。
- Loon 里的 Tailscale 节点重新授权后地址可能变，`rules.nft` 和权限里的地址要跟着改。
- 已经实测：SideStore 经这条路，把 95 MB 的安装包装到了手机上，用时 99 秒，服务器在国外。

## 参考

- [huchunju1/baristore-loopback](https://github.com/huchunju1/baristore-loopback)：服务器转发的做法
- [SideStore](https://github.com/SideStore/SideStore)
