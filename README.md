<p align="center"><img src="docs/images/icon.png" width="88" alt="NotchTempo"></p>
<h1 align="center">NotchTempo · 律动岛</h1>
<p align="center"><strong>一个更好的 macOS 灵动岛播放器</strong><br>Your music. Your Mac. One notch.</p>
<p align="center"><a href="https://github.com/YiiWHU/NotchTempo/releases/latest">下载最新版</a> · <a href="README.en.md">English</a> · <a href="https://github.com/YiiWHU/NotchTempo/issues">问题反馈</a> · <a href="LICENSE">MITNC-1.0</a></p>

把鼠标移到 MacBook 刘海下沿，就能查看 CPU、内存和整机功耗，顺手切歌、调音量。移开鼠标，卡片自动收起。没有刘海的 Mac 也可以从菜单栏打开。

**macOS 12+** · **Apple Silicon / Intel** · **Apple Music / QQ 音乐**

![悬停展开、连接耳机、播放与切歌、展开 CPU 明细、移开自动收起](docs/images/demo.gif)

演示使用独立版测试面板。鼠标动作、歌曲、封面、设备与读数均为模拟数据。

<details>
<summary>查看浅色与深色外观</summary>

| 浅色 · 扬声器输出 | 深色 · 耳机输出 |
| :---: | :---: |
| ![浅色卡片，三组仪表下方显示歌曲、音量和连接耳机按钮](docs/images/light.png) | ![深色卡片，显示正在播放的歌曲、耳机输出和音量](docs/images/dark.png) |

</details>

## 快速开始

1. 在 [Releases](https://github.com/YiiWHU/NotchTempo/releases/latest) 下载以 `-macOS-universal.zip` 结尾的独立版。它自带界面与采样程序，无需安装 Übersicht。
2. 解压，把 `NotchTempo.app` 拖到「应用程序」并打开。图标在菜单栏，Dock 中不会出现常驻窗口。
3. 将鼠标移到刘海下沿，或点菜单栏波形图标选择「显示面板」。从「音乐来源」选择自动切换或固定播放器。

从早期 Desk Pulse 版本迁移时，请先退出旧版，避免两个应用同时处理音量切换。NotchTempo 使用新的应用标识，播放器偏好、耳机记录与权限需要重新设置。

**从源码运行**需要安装 Xcode 或 Command Line Tools。已下载源码的用户可直接在项目根目录从第三行开始。

```sh
git clone https://github.com/YiiWHU/NotchTempo.git
cd NotchTempo
bash native-app/build.sh
open "NotchTempo.app"
```

构建会在根目录生成 `NotchTempo.app` 和 `NotchTempo.zip`。脚本使用本地临时签名（ad hoc），没有经过 Apple 公证。若系统拦截下载的应用，建议从已检查的源码自行构建。

> **音量提示**　独立版调整的是 Mac 的系统输出音量，会影响其他应用。首次启动保留当前音量。运行期间，系统输出切到耳机时会设为 **25%**，从耳机切回扬声器等可调输出时会设为 **0%**。面板收起时也生效。手动调节后的音量会保持到下次切换输出。

## 使用卡片

| 操作 | 效果 |
| --- | --- |
| 悬停刘海下沿，或点菜单栏波形图标 → 显示面板 | 打开卡片。指针移入卡片后可以继续操作 |
| 点 CPU 环 | 展开或收起各核心占用、可用频率和最近 28 个 CPU 采样点 |
| 点内存环 | 打开 macOS「活动监视器」 |
| 点封面或播放器图标 | 打开卡片当前对应的播放器 |
| 点上一首、播放 / 暂停、下一首 | 只控制卡片显示的播放器 |
| 点「连接耳机」 | 尝试连接上次使用的已配对蓝牙耳机，悬停可查看目标名称 |
| 菜单栏波形图标 → 降低背景透明度 | 给玻璃背景加一层随系统外观变化的浅色或深色底色。偏好保存在本机 |

### 播放器与耳机

- **音乐来源**决定控制谁。默认自动切换，优先选择正在输出声音的应用。无法区分时参考上次的播放来源，也可以在菜单中固定选择一个播放器。
- **默认播放器**决定两个应用都已退出时点击图标会打开谁。可选 QQ 音乐、Apple Music 或上次播放的应用。这个选项不会修改 macOS 的默认应用。
- **耳机重连**只在点击按钮后发起。没有保存记录时，会尝试最近使用的已配对耳机。NotchTempo 不会开启系统蓝牙或配对新设备。连接过程中手动改选其他输出时，会保留你的选择。
- **输出设备**在 macOS 14.2 及以上可按应用识别，也支持 Apple Music 选用的 AirPlay 目标。读不到播放路径时，卡片标注「系统输出」。若设备需要单独调音，音量可能显示「—」。

## 权限与数据

单独查看系统指标无需配置播放器。使用音频功能时，根据需要授权。

| 功能 | 设置方法 |
| --- | --- |
| Apple Music | 首次使用时允许 NotchTempo 控制「音乐」。可在「系统设置 → 隐私与安全性 → 自动化」中检查 |
| QQ 音乐 | 点卡片的「打开设置」或「音乐来源 → QQ 音乐控制设置…」。在 macOS 27.3 的「隐私与安全 → 系统与 App 保护覆盖」中添加 NotchTempo，选取 QQ 音乐。使用旧版权限界面的系统可在「辅助功能」中启用 NotchTempo |
| 蓝牙重连 | 首次点击「连接耳机」时，按系统提示允许蓝牙访问。耳机需要先在 macOS 中配对 |

**只有封面却不能切歌？** 更新本地签名的应用后，系统可能要求重新授权。请在权限页面重新选取「应用程序」中的 NotchTempo，授权后再展开卡片。

**歌曲信息没有及时更新？** 面板展开期间每秒检查一次播放器。QQ 音乐优先读取中文播放栏，后台通过只读查询本机「最近播放」记录补全歌曲信息。如果播放器尚未写入记录，可打开 QQ 音乐主窗口让卡片重新读取。适配时使用的 QQ 音乐版本为 11.12.0，界面和数据库结构变化可能影响识别。

**本机与网络**　系统指标在本机采集。播放器偏好、背景选项和上次使用的蓝牙耳机名称及地址保存在本机。Apple Music 封面来自「音乐」应用。QQ 音乐封面使用专辑编号向 `y.gtimg.cn` 请求，不附带账号或播放列表。封面缩略图仅在内存中缓存，获取失败时显示应用图标。

## 如何读懂三个圆环

- **CPU**　每 3 秒采样一次，在约 350 毫秒内统计非空闲时间。绿色和蓝色分别表示性能核与能效核对总占用率的贡献，两段相接，相加为总占用率。只有总量时显示单色。Intel Mac 的编号对应逻辑处理器。
- **内存**　从匿名内存中扣除可清除页，再加上锁定内存和压缩器占用，估算已用物理内存。结果可能与「活动监视器」略有差异。
- **功耗**　在支持的 MacBook 上，接电时读取 `SystemLoad`，表示整机负载，不含电池充电及适配器损耗。使用电池时按放电电流和电压估算。圆环满刻度为 50 W，超过时仍显示实际数字。没有有效读数时显示「—」。

在兼容的 Apple Silicon 机型上，频率按 IOReport 性能状态的活跃时间加权。部分芯片在限温或限功耗时可能只报告请求频率。IOReport 属于非公开接口，系统或硬件变化可能导致部分数据不可用。

## 可选的 Übersicht 桌面版

偏好把卡片固定在桌面右上角时，可以使用 [Übersicht](https://tracesof.net/uebersicht/)。桌面版提供三个仪表、CPU 明细和 Apple Music 播放控制。QQ 音乐、刘海悬停、系统音量和蓝牙重连由独立版提供。

1. 安装并打开 Übersicht，解压以 `-Uebersicht.zip` 结尾的发布包。从源码构建时，先执行下方的打包命令。
2. 在 Übersicht 菜单中选择 **Open Widgets Folder**，放入解压后的整个 `notchtempo.widget` 文件夹，保留原名。必要时选择 **Refresh All Widgets**。
3. 设置 **Interaction Shortcut**，按住快捷键点击卡片。按需允许 Übersicht 使用辅助功能和控制「音乐」。

## 开发与打包

使用 macOS SDK 15.2、26.5 和 27.2 验证过通用二进制构建。使用 26 或更高版本 SDK 构建并在 macOS 26 及以上运行时，面板使用系统 Liquid Glass。较早的 SDK 或系统使用 `NSVisualEffectView` 毛玻璃。

```sh
# 音量、耳机重连和歌曲信息测试
bash scripts/test.sh

# 在已登录图形桌面的 Mac 上运行界面测试
bash native-app/build.sh
bash scripts/test.sh --ui

# 从列入清单的源文件构建发布包
bash scripts/package.sh
(cd dist && shasum -a 256 -c SHA256SUMS.txt)
```

[打包脚本](scripts/package.sh) 从 [Info.plist](native-app/Info.plist) 读取版本号，在 `dist/` 输出源码包、独立版、Übersicht 版和 `SHA256SUMS.txt`。源码包不包含已编译的应用或采样程序。

| 路径 | 内容 |
| --- | --- |
| [native-app/](native-app/) | AppKit 面板、WebKit 页面、音频设备、蓝牙、播放器与封面 |
| [notchtempo.widget/index.jsx](notchtempo.widget/index.jsx) | 两个版本共用的界面和交互 |
| [notchtempo.widget/lib/](notchtempo.widget/lib/) | Objective-C 系统采样器、Apple Music 自动化脚本 |
| [native-app/tests/](native-app/tests/) | 使用模拟设备和本地曲目数据的测试 |
| [scripts/](scripts/) | 测试与发布脚本 |

## 反馈与卸载

遇到问题时，请在 [Issues](https://github.com/YiiWHU/NotchTempo/issues) 说明 macOS 和应用版本、芯片型号、播放器版本、触发步骤及预期结果。请先遮挡设备名称、蓝牙地址、用户名和播放记录。

在菜单栏选择「退出 NotchTempo」，再从「应用程序」移走 App。桌面版可直接从 Übersicht 的组件目录移走 `notchtempo.widget`。退出应用不会恢复已调整的系统音量。

## 参考

- [Übersicht 组件命令接口](https://github.com/felixhageloh/uebersicht#running-shell-commands)
- [macmon 的采样方法](https://github.com/vladkens/macmon#how-it-works)与[频率读数差异讨论](https://github.com/vladkens/macmon/issues/78)
- [macwatt 功耗遥测字段](https://github.com/ytomasch/macwatt)

## 许可证

NotchTempo 采用 [MIT + NO CLAUDE 许可证（MITNC-1.0）](LICENSE)，标识符为 `LicenseRef-MITNC-1.0`。

除第 2 条列明的 Anthropic 及其他排除方外，使用者可按许可条款使用、修改、分发和销售本项目。再分发时须保留版权声明、许可声明和第 2 条的限制。独立用户出于自身目的选择工具时，适用第 2(c) 条。

由于存在针对特定主体的限制，本项目按「源码可用」方式发布，不符合 [OSI 开源定义第 5 条](https://opensource.org/osd#persons-or-groups)。完整条款以仓库中的 [LICENSE](LICENSE) 为准。
