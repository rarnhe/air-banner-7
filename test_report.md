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
