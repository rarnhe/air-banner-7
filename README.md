# Air Banner

面向越狱 iOS 7 的 arm64 横幅定制工具。点击 Air Banner 图标开启或关闭，首次安装默认关闭。由 airbanner7d 串行保存开关状态，SpringBoard 加载 AirBanner7.dylib，调整已选应用的原生通知横幅。无需网络服务。

## 配置

编辑 `/var/mobile/Library/AirBanner7/config.json`，保存后在下一条横幅验证。安装时保留已有配置。默认选择日历和照片。仅 apps 中匹配的应用使用自定义样式，其他应用沿用系统样式。

```json
{
  "banner": {"top_offset_ratio": 0.9, "show_title": false, "font_size": 15},
  "apps": {
    "com.apple.mobilecal": {"show_title": true},
    "com.apple.mobileslideshow": {"font_size": 5}
  }
}
```

apps 的键是应用 Bundle ID，最多 32 条。每条可单独覆盖纵向位置比例、标题显示、字号和 font_name。支持横竖屏、键盘避让和下滑收起。JSON 语法错误时保留当前进程已加载的配置。

## 构建与安装

使用 Node 24、Linux 或 Windows + WSL2、Theos 和 iPhoneOS 11.4 SDK。运行 `npm test`、`npm run build`、`npm run verify:packages`。构建输出为 dist/AirBanner7.ipa 和 dist/com.local.airbanner7_1.0.0_iphoneos-arm.deb。

连接单台已信任设备，准备 libimobiledevice、iproxy、SSH 和设备上的 OpenSSH。执行 `node scripts/install-ipa-deb.ts` 安装两件套。卸载执行 `node scripts/uninstall-ipa-deb.ts`，保留运行目录。卸载后重启 SpringBoard。
