# Air Banner 测试报告

基线为 main 的 edc8017，保留 app.manifest.json 原文。

| 检查 | 结果 |
| --- | --- |
| Node 24 + GCC，横竖屏、键盘、位置、手势、配置继承 | 通过 |
| 清单、图标、plist、目录及通知协议 | 通过 |
| GCC ASan + UBSan | 通过。本机受 ptrace 限制，关闭泄漏检查，CI 使用默认设置 |
| bash -n scripts/build.sh | 通过 |

完整 CI 覆盖 Ubuntu GCC / Clang、Windows、TypeScript、Theos arm64 编译和 IPA / DEB 结构检查。每次提交的执行结果以 GitHub Actions 为准。

未连接 iOS 7 真机。需检查图标切换和重启后的状态、日历与照片样式、未配置应用保持系统行为、键盘避让、旋转与滑动收起。

## 验证记录

- 初轮 Theos 编译发现图标查询缺少 dlfcn.h，已恢复。清单校验发现 IPA 版本仍为 1.0，已对齐为 1.0.0。
- [4a1a5e3 的 Actions 记录](https://github.com/rarnhe/air-banner-7/actions/runs/53123221888) 三项通过。Ubuntu 覆盖 GCC、Clang、ASan、UBSan 和 TypeScript，Windows 覆盖主机脚本与类型检查，Theos 编译和包校验通过。DEB 仅允许横幅动态库、过滤 plist、守护进程和启动 plist 四个文件。
- 在临时目录运行 postinst 的初始化片段，首次生成关闭状态和两条应用规则。修改配置并开启后再次执行，两份文件均保留。此项未执行设备端 launchctl 或 SpringBoard 重启。
- 移除旧角标及卸载限制后，本地 npm test 与 git diff --check 通过。最终提交的两个测试轨道可在 [PR #1 检查](https://github.com/rarnhe/air-banner-7/pull/1/checks) 核对。

## 配置文件更名

统一使用 `config.json`，同步运行时读取、安装初始化、权限、包校验和 README；新增路径一致性及旧文件名排除断言。配置结构不变，不自动迁移旧文件。最终测试结果以本次提交的 GitHub Actions 为准。
