在云端编译 [SideStore](https://github.com/SideStore/SideStore)（AGPL-3.0），带 Apple ID 登录修复：

- `sidesign-pr15.patch`：上游待合并的 SideStore/SideSign#15（解决 -20970）
- `sidestore-defaults.patch`：两个默认值，免得登录报 -29004 / 503；登录辅助默认用 mac-ani.jkcoxson.com（设备上生成要从 zzz.haus 下载，常超时）
- `minimuxer-wifi-under-vpn.patch`：开着 Loon 这类全局 VPN 时，系统只报告“走 VPN”，原版会误判成没有 Wi-Fi；改成直接看 Wi-Fi 网卡有没有地址
- `sidestore-wait-for-pairing.patch`：快捷指令在 SideStore 没运行时触发续签，会抢在配对文件读完之前开始，报 “Pairing Required”；改成先等启动检查做完（最多 12 秒）

上游合并并发布后，这个分支就没用了。
