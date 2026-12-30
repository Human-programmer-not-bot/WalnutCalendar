# 胡桃日历

一款适用于 macOS 14 及以上版本的木纹月历。翻页查看农历和节假日，点选日期查看当天的安排。

[下载最新版本（Apple 芯片 Mac）](https://github.com/Human-programmer-not-bot/WalnutCalendar/releases/latest/download/WalnutCalendar-macOS-arm64.zip) · [历史版本和 SHA-256 校验文件](https://github.com/Human-programmer-not-bot/WalnutCalendar/releases)

![胡桃日历主界面，左侧月历显示农历、节日和活动圆点，右侧列出当天的三条示例日程](design/walnut-calendar.webp)

## 使用

朱红色圆钮只标记今天，并且只在今天所属的月份出现。翻到其他月份时，侧栏默认显示全月安排。单击日期可用细圈选中并查看当日安排。未选中日期时，新建日程默认从所浏览月份的第一天开始，可在编辑窗口修改。

将下载的 ZIP 解压，把「胡桃日历」拖入「应用程序」。本地编译时可直接打开 `dist/胡桃日历.app`。单击日期查看当日安排，右键日期可新建日程或编辑已有项目。点顶部年月能跳转到指定日期。点击右侧日程查看备注、更改时间、选择标记颜色或删除。

在月历纸面上用触控板双指滑动，或按住鼠标左键拖动。向左或向上翻到下个月，向右或向下翻到上个月。鼠标滚轮也能翻月。右侧日程列表可独立滚动。

主窗口已隐藏左上角的红黄绿按钮。拖动顶部木纹空白区域可移动窗口，双击该区域可缩放窗口。

### 在线更新

从 1.5 开始，在 macOS 菜单栏选择「胡桃日历 → 检查更新…」即可检查新版本。1.4 及更早的版本需要先手动安装一次[最新版](https://github.com/Human-programmer-not-bot/WalnutCalendar/releases/latest)。

- 「自动检查更新」默认开启，应用运行期间约每天检查一次。关闭后仍可手动检查。
- 「自动下载并安装更新」默认关闭。开启后，Sparkle 会在后台下载更新，通常在退出应用时安装。需要授权时会提示确认。
- 检查更新会连接 GitHub 获取签名清单，不会上传日程内容。应用会校验清单和安装包的签名。社区版未经 Apple 公证，更新后 macOS 可能要求重新授权日历。遇到这种情况，请按 ⌘, 选择「确认日历访问权限」。

### 显示设置

单击左上角的滑杆图标，选择菜单栏「日历 → 显示设置」，或按 ⇧⌘D。可以分别开关农历、节日和节气、休假及调休标记、活动圆点和右侧日程栏。默认全部开启，修改后立即生效，重启后保留。

关闭农历、节日和节气、活动圆点后，日期数字会居中。隐藏活动圆点不影响日程栏、右键菜单或搜索。显示设置只保存在本机，不更改日程、订阅或同步来源。

| 快捷键 | 操作 |
| --- | --- |
| ⇧⌘D | 显示设置 |
| ⌘, | 日历来源与同步 |
| ⌘N | 给选中日期添加日程 |
| ⌘F | 按标题或备注搜索 |
| ⌘T | 回到今天 |
| ⌘← 或 ⌘→ | 上个月或下个月 |
| ⌃⌘S | 显示或隐藏日程栏 |
| ⌘W | 关闭窗口 |
| ⌘M | 最小化窗口 |

## 日历来源与同步

单击左上角的滑杆图标，选择面板底部的「日历来源与同步」，或按 ⌘, 直接打开。首次使用时点「连接系统日历」，按 [Apple 的日历权限要求](https://developer.apple.com/documentation/eventkit/accessing-the-event-store)允许完全访问。默认不连接，连接后只加载所选日历的日程。

- **和 iPhone 同步**。两台设备使用同一 Apple 账户并开启 iCloud 日历。勾选要显示的 iCloud 日历，再将可写的日历设为「新日程默认保存到」，点击「完成」。新建时也可单独选择保存位置。同步由系统处理，已有本地日程保留在此 Mac。
- **节假日**。在「日期下方的节假日」中选择专门的节假日日历。它的标题会和内置节名合并，明确标注「放假」「补班」的安排优先，侧栏不重复列出。如果还没有订阅，可在设置里输入可信的 webcal 链接，也可在系统「日历」中使用「文件 → 新建日历订阅」。按 [Apple 订阅说明](https://support.apple.com/zh-cn/102301)将位置设为 iCloud，确认后返回胡桃日历刷新。
- **读写范围**。可新建、修改和删除可写日历里的普通定时日程。订阅、全天、重复及带邀请的日程只读。相邻月份优先复用已加载的数据，系统日历更新或应用回到前台时刷新。打开搜索后，搜索范围覆盖所有本地日程和当前浏览月及前后各 12 个月的系统日程。
- **隐私**。应用在本机保存日历来源选择和显示设置，系统日程内容仅在内存中展示。断开会清除来源选择和已加载的日程，不会删除系统中的日程或订阅。可在「系统设置 → 隐私与安全性 → 日历」撤销权限。

## 本地日程与备份

选择「仅此 Mac」的日程存储在 `~/Library/Application Support/WalnutCalendar/events.json`，首次保存时创建。日程按本机时区显示。在多个实例中分别修改不同的日程可以合并保存。若同一条日程已被其他实例修改或删除，应用会阻止覆盖并提示冲突。

每次改写非空的本地日程文件前，应用会在同目录的 `events.json.backups` 中备份旧版本，保留最近 5 份。备份可能包含已删除的日程和备注，不含系统日历数据。备份和原文件在同一台 Mac 上，不能替代异地备份。

如需恢复，先退出所有胡桃日历实例，另存当前的 `events.json`。将备份目录中需要的 `events-编号.json` 复制到上一级目录，改名为 `events.json`，再打开应用。编号越大，版本越新。

## 构建

### GitHub Actions

向 `main` 推送或提交以它为目标的拉取请求时，[Build macOS](https://github.com/Human-programmer-not-bot/WalnutCalendar/actions/workflows/macos.yml) 会运行测试、构建 Apple 芯片版本并检查 ZIP 内的应用签名与资源。也可以在工作流页面点击 **Run workflow** 手动构建。

从 [Releases](https://github.com/Human-programmer-not-bot/WalnutCalendar/releases) 下载发布包和配套的 `.sha256` 文件，在下载目录中运行 `shasum -a 256 -c WalnutCalendar-macOS-arm64.zip.sha256` 可验证文件完整性。Actions 页面中的临时构建产物保留 14 天，发布包不受此限制。

主仓库的 `main` 分支构建使用工作流运行编号加 18 作为递增的 `CFBundleVersion`。发布时，Sparkle 用 Ed25519 签署 ZIP 和 `appcast.xml`，与校验文件一起发布到同一个 Release。工作流仅在主分支发布时向签名步骤提供 `SPARKLE_PRIVATE_KEY`。缺少密钥或与应用内公钥不匹配时，工作流会停止发布。拉取请求只构建和测试。

云端构建使用 macOS 临时签名。Sparkle 更新签名与 Apple 代码签名分开管理。自行分发时请使用独立的密钥对、更新清单地址和发布仓库，勿将私钥提交到 Git。

### 本机构建

在配有 Xcode 和 Swift 6 的 Mac 上，从项目目录执行以下命令。首次构建由 SwiftPM 下载并校验 [Sparkle](https://sparkle-project.org/)。

```sh
swift test
./scripts/package.sh
```

脚本会生成当前 Mac 架构的应用和 ZIP 压缩包，未进行 Apple 公证。也可通过 Xcode 打开 Package.swift 运行调试版。

长期使用时，先用 `security find-identity -v -p codesigning` 查看签名身份，再运行 `git config --local walnutcalendar.signingIdentity "证书指纹"`，将 Apple Development 证书的指纹保存在本地仓库配置中。打包后把应用放到 `/Applications/胡桃日历.app`，更新时沿用同一签名身份和安装路径。若切换签名后需要确认权限，按 ⌘, 选择「确认日历访问权限」，可以保留原来的日历来源。

环境变量 `CODE_SIGN_IDENTITY` 可覆盖本地配置。未配置且尚未安装时使用临时签名。已安装时脚本会阻止意外回退到临时签名。

## 农历和节假日

公历日期下方以小号宋体显示农历，初一通常显示月名。节日以朱红小字标注。鼠标悬停或单击日期可查看完整农历和节名。农历使用系统中国历按公历年月日换算，清明节按北京时间太阳视黄经过 15° 估算，极接近午夜时可能相差一天。

右上角的「休」「班」标记依据国务院办公厅发布的 [2025 年](https://www.forestry.gov.cn/c/www/szxx/594663.jhtml)、[2026 年](https://www.beijing.gov.cn/zhengce/zhengcefagui/202511/t20251104_4258873.html)、[2027 年](https://www.forestry.gov.cn/lyj/1/szxx/20261105/695102.html)安排，分别表示假期和调休补班。其他年份的调休标记依赖所选节假日订阅。

## 鼠标翻页

按住月历纸面拖动，纸张会从对应边缘卷起。沿对角线拖动可以调整卷角，按住不动可以停在半页。快速轻甩或拖出约五分之一页后松开即可翻月，拉回起点再松开会回弹。滚轮、月份箭头和快捷键同样会播放翻页动画。开启 macOS「减弱动态效果」或无法使用 Metal 时，日历直接切换月份。

## 界面设计

视觉参考为 [胡桃木极简版](design/walnut-calendar-v3.png)。[胡桃木底纹](Sources/WalnutCalendar/Resources/Walnut.png) 由内置 image_gen 按[提示词](design/wood-prompt.txt)生成。纸面、漆面日期和叠页效果由 SwiftUI 绘制。
