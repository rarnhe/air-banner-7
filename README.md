# Air Banner

Air Banner 为已越狱的 **iOS 7 arm64** 设备定制原生通知横幅。点一下主屏幕图标开启，再点一下关闭。无需打开设置界面，也无需联网。

| 未激活 · 竹竿向上顶 | 已激活 · 石板落下 |
| :---: | :---: |
| ![小人举起长竹竿](Resources/Icon-76@2x.png) | ![石板下落，小人跑出画面](Resources/Icon-On-76@2x.png) |
| 保持系统横幅样式 | 对匹配的应用使用自定义样式 |

首次安装默认关闭。安装 IPA 和 DEB 后，等待 SpringBoard 重启，点击图标切换到石板图案。用日历提醒试验，横幅应靠近屏幕底部并保留标题。再点一次图标即可恢复系统样式。

## 配置横幅

编辑设备上的 `/var/mobile/Library/AirBanner7/config.json`。安装脚本仅在文件不存在时写入以下配置。

```json
{
  "banner": {"top_offset_ratio": 0.9, "show_title": false, "font_size": 15},
  "apps": {
    "com.apple.mobilecal": {"show_title": true},
    "com.apple.mobileslideshow": {"font_size": 5}
  }
}
```

`banner` 提供共用样式，`apps` 按应用的 Bundle ID 选择横幅，最多支持 32 条规则。应用只需填写想覆盖的字段。上例中，日历显示标题，正文为 15 点。照片隐藏标题，正文为 5 点。其他应用保持系统样式。

| 字段 | 用法 |
| --- | --- |
| `top_offset_ratio` | 取值 0 到 1，0 靠上，1 靠下。横幅会随屏幕旋转调整位置并避开键盘。 |
| `show_title` | 用 `true` 显示标题，或用 `false` 隐藏标题。 |
| `font_size` | 正文字号，单位为点。填 0 沿用原字号。 |
| `font_name` | 可选，填写设备已安装的字体名称。找不到字体时使用系统字体。 |

- 想让某个应用直接使用共用样式，在 `apps` 中添加该应用的 Bundle ID，并将值设为 `{}`。
- 想让所有应用使用共用样式，将 `apps` 设为 `{"*": {}}`。单独列出的应用规则优先于 `*`。设为 `{}` 则没有应用匹配。
- 保存后用下一条通知检查效果。JSON 解析失败时，SpringBoard 继续使用本次进程已加载的配置。修正后重新保存。旧版配置不会自动迁移，请先备份再将原设置写入 `config.json`。

## 构建与安装

推荐 Node.js 24 和 Linux，Windows 用户可使用 WSL2 Ubuntu。准备 Git、Make、GCC 和打包工具。构建脚本会检查 Theos、iOS 交叉编译工具链和 iPhoneOS 11.4 SDK。

```sh
npm test
npm run build
npm run verify:packages
```

构建后在 `dist/` 中取得以下文件，也可以下载 [GitHub Actions](https://github.com/rarnhe/air-banner-7/actions) 的 `airbanner7-ios7-arm64-packages` 构建产物。

| 文件 | 用途 |
| --- | --- |
| `AirBanner7.ipa` | 提供主屏幕开关和两套图标。直接启动时发送切换请求并退出。 |
| `com.local.airbanner7_1.0.0_iphoneos-arm.deb` | 依赖 MobileSubstrate。由 `AirBanner7.dylib` 在 SpringBoard 中处理横幅与图标，由 `airbanner7d` 将开关状态保存到运行目录的 `state` 文件。 |
| `install-ipa-deb.ts` | 通过 USB 安装，默认同时安装 IPA 和 DEB。 |

电脑端准备 libimobiledevice、ideviceinstaller、iproxy 和 SSH，设备端安装 OpenSSH。用 USB 连接一台已信任的设备，在包含三个文件的目录中运行以下命令。

```sh
node install-ipa-deb.ts
```

若设备已安装当前版本的 DEB，只更新图标可运行 `node install-ipa-deb.ts ipa`。仅安装 DEB 不会更新主屏幕图标。卸载时在仓库根目录运行 `npm run uninstall:ios7`，然后重启 SpringBoard。运行目录会保留。

## 验证

[双轨测试](test_report.md) 分别覆盖主机测试和 iOS 7 arm64 构建。图标位于 [Resources](Resources)，未激活状态使用 `Icon-*`，激活状态使用 `Icon-On-*`。每套包含 40、76、80、120 和 152 像素五种规格。打包校验会逐一核对 IPA 中的图标和仓库原图。
