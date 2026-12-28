在云端编译 [SideStore](https://github.com/SideStore/SideStore)（AGPL-3.0），带 Apple ID 登录修复：

- `sidesign-pr15.patch`：上游待合并的 SideStore/SideSign#15（解决 -20970）
- `sidestore-defaults.patch`：两个默认值，免得登录报 -29004 / 503

上游合并并发布后，这个分支就没用了。
