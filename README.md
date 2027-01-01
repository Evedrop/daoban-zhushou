# 倒班助手（班表闹钟）· iOS 17+ 排班 + 系统级闹钟

按周期规律自动排班，在每个班次开始前用系统闹钟（**iOS 26+ AlarmKit**，**iOS 17–25 自动回退定时通知**）响铃的排班 App。
适用范围：五班三倒、四班三倒、做二休二等固定周期的轮班；支持班组轮转、单日改班、换班找人。

| 目录 | 内容 |
| --- | --- |
| `ShiftAlarm/` | 原生 iOS 工程（SwiftUI + AlarmKit 弱链接 + ActivityKit + EventKit），**iOS 17.0+** |
| `prototype/` | 可点击的网页交互原型（单 HTML 文件，任何浏览器直接打开） |
| `AndroidApp/` | 安卓工程（Kotlin + Compose，三星手机验证过） |
| `.github/workflows/build-ipa.yml` | GitHub Actions 构建 → 生成未签名 IPA → 自动发布到 Releases |

---

## 一、下载安装

最新版 IPA（免登录直链，每次出包自动更新）：

```
https://github.com/Evedrop/daoban-zhushou/releases/latest/download/ShiftAlarm-unsigned.ipa
```

### 用 SideStore 安装（推荐，手机端续签）

1. iPhone 安装 **LocalDevVPN**（App Store 免费）并连接
2. 打开 SideStore → **+** → 从文件导入 → 选 IPA
3. 弹「App Contains Extensions」→ 选 **Keep App Extensions (Use Main Profile)**（保留 Widget 扩展，灵动岛/锁屏卡片才能用）

### 用 Sideloadly 安装（电脑端，7 天需重签）

1. USB 连接 iPhone（信任此电脑）
2. 打开 Sideloadly → 载入 IPA → 输入 Apple ID 密码 → 输入 6 位验证码 → Start

> 免费 Apple ID 签名的 App 有效期 **7 天**，到期后打不开。SideStore 会在手机端自动续签（需保持 LocalDevVPN 连接 + 每天定时打开 SideStore 一次）。

---

## 二、主要功能

### 1. 排班

- **周期规律**：预设五班三倒（10 天一轮）、四班三倒、做二休二、做一休一、做五休二、白夜休休、三班轮转；也支持自定义循环
- **班组轮转**：最多 8 个班组，错位排班；班组名可改
- **快速排班**：选班组 → 点某天 → 选那天的班 → 同一天有多个同班次时选「第几个」→ 逐天微调 → 应用到整张表
- **单日调整**：月历点某天 → 改当天班次 / 开关当天闹钟 / 恢复为循环规律
- **月历**：点日期改班、左右滑动切月、点击月份标题快速跳转任意年月（含回到本月）、离线中国法定节假日与农历显示及「接下来的法定节假日」卡片、月度统计（各班次天数、出勤/休息、法定节假日出勤天数、工时）
- **班表长图导出**：月历右上角一键导出本月班表 3× PNG 长图，方便微信转发或保存相册
- **年度排班盘点**：设置 → 排班内查看全年出勤、休息、累计工时、法定节假日坚守天数与各班次占比分布，支持一键导出 3× PNG 年度长图

### 2. 系统闹钟（iOS 26+ AlarmKit / iOS 17–25 本地通知回退）

- 未来 **30 天** 的闹钟一次排进系统（每个班次提前 N 分钟响）
- **iOS 26+**：走 AlarmKit 系统级闹钟，静音 / 专注模式下也会响
- **iOS 17–25**：`AlarmKit` 采用弱链接（启动不会闪退），自动回退为 `UNUserNotificationCenter` 的 `timeSensitive` 本地定时通知（静音/专注模式下可能不响，声音最长 30 秒）
- 改班、改时间、改天气提前量后自动重排，界面、桌面小组件与系统排程使用同一份计算逻辑
- **20 秒真机测试**：20 秒后响一次，用来确认当前签名下权限和声音是否正常

### 3. 实时活动（锁屏卡片 + 灵动岛）

- 班次开始前 3 小时 ~ 下班期间显示：当前班次、开始/结束时间、实时倒计时
- 卡片由系统自己跳秒（`Text(timerInterval:)`），不依赖 App 刷新
- 重复打开 App 会**复用已有卡片**，不会堆叠多条；下班后自动结束

### 4. 天气联动（自动定位 / 手动城市，默认杭州）

- 查询 Open-Meteo（免费，无需 key）未来 24 小时天气；**闹钟页常驻显示天气卡片**（平时显示城市、天气与温度区间，点击或下拉即可刷新；请求失败显示重试提示）
- **自动定位**（CoreLocation + 并行反向地理编码，不阻塞天气请求，带 8 秒定位 / 10 秒授权超时回退）；设置里也可以关掉定位，**手动选城市**（内置 40 城 + 地理编码搜索，默认杭州）
- 有**雨雪 / 结冰 / 大风**预警时，**次日闹钟自动提前 10 分钟**，卡片高亮提示，并同步更新排班页、闹钟页、桌面小组件与锁屏卡片
- 天气接口失败不影响闹钟：照常按原时间排

### 5. 睡眠建议

- 以「**下一个上班闹钟**」（`upcomingAlarms`，和闹钟页同源）倒推入睡时间：闹钟时刻 − 7 小时，显示在闹钟页
- 例：明天中班 16:00（闹钟 15:30）→ 今晚 08:30 前睡；明天早班 8:00（闹钟 07:30）→ 今晚 00:30 前睡
- 夜班当天提示「13:00–15:00 补个觉」；未来几天没班时提示好好放松
- 可选的**睡前本地通知**（比建议入睡时间提前 20 分钟），设置里可关

### 6. 班组对照

- **今天谁上班**：一览今天各班组班次，点某个班组看它未来 7 天
- **同休查询**：查未来 30 天与「周末双休」或其他班组共同休息的日子
- **换班找人**：选日期 + 班次，筛出那天「休息可代班」和「同班次可对调」的班组，可一键带入换班账本
- **换班账本**：独立卡片（单人与多班组均可用），可填写对方姓名与班组，明确区分「我欠对方 / 对方欠我 / 互相对调」，支持标记待还/已还清；单日详情改班后也可一键「因换班调整？顺手记一笔」直接带入当天班次记账
- **本周 / 整月**：整月按 10 天一块分三段显示，不用横向滑动

### 7. 请假 / 加班 / 调休

- 单日详情里按天标记：**请假**、**调休**、**加班**（加班按 +1h 累加，最长 4h），并支持填写单日出门备忘 / 简短备注
- **出门备忘（按天 + 按班次双层）**：班表页/闹钟页顶部大卡片、闹钟列表每一行、单日详情及班次时间设置均提供一键入口；支持「只记这一天」与「每次该班次固定带」双层合并提醒，留空不占界面
- 请假 / 调休当天**自动跳过闹钟**；加班**延长下班时间**（实时活动结束时间跟着变）
- 月历摘要分开显示「请假 N 天 · 加班 N 天」
- 标记与备注独立存在 `dayMarks`（不塞进 Plan），旧数据升级不会解码失败

### 8. 排班模板与自定义班次

- 预设模板：五班三倒、做二休二、做一休一、做五休二、四班三倒、白夜休休、三班轮转、
  **护士排班（白/小夜/大夜）**、**做四休二**、**大小周**、**长白班**、**上24休48**、**做六休一**
- 护士模板**自带班次定义**（白班 / 小夜 / 大夜 / 休息），套用即生效，不会拿早中夜硬套
- 模板套用时会把自带的班次名称、简称、颜色、起止时间、提前量一起替换
- 支持**自定义班次**（3 个槽位：自定义 1/2/3），可改名 / 改色 / 改起止时间 / 改提前量；班次时长支持 **1–24 小时**，每个班次支持最多 **3 个闹钟**（主闹钟 + 第二/第三闹钟，全 24 小时可选，夜班晚间额外闹钟自动落在前一天晚上）
- 底部图例只显示当前循环实际用到的班次

### 9. 桌面小组件（小 / 中 / 大 / 锁屏）

- 小号桌面组件、中号桌面组件（含未来 5 天班次条）、大号桌面组件（含未来 7 天排班一览）+ 锁屏 inline / rectangular 组件，带随今日班次色变化的右上角柔和光晕与等宽闹钟栏
- 使用 **`StaticConfiguration` + `TimelineProvider`**（不依赖 Xcode 的 `Metadata.appintents`，无论 GitHub Actions 还是 Windows `xcross` 构建都能直接正常显示）
- 数据通过 **动态 App Group**（`Shared/AppGroup.swift`）共享：自动按签名描述文件 `embedded.mobileprovision` / `Info.plist` 中的 `AppGroupId` / Bundle ID 解析真实容器名，兼容 `xcross`（`group.XCR-...`）、SideStore 与 Xcode
- App 启动和每次排班同步后都会调用 `WidgetBridge.update` 写入快照并主动 `reloadAllTimelines()`；Widget 每 30 分钟或跨零点刷新
- ⚠️ 免费 Apple ID 签名若未分配 App Groups，小组件会显示「打开 App 同步今日班表」提示

### 10. 字号四档

- 设置里可选 **小 / 标准 / 大 / 特大**（0.9 / 1.0 / 1.12 / 1.25）
- 全局生效：所有 `.font(.system(size:))` 统一改走 `.font(.app(...))`，随档位缩放
- 深浅色自动适配

### 11. 新手引导

- 首次启动三步：**选模板 → 选班组 → 确认生成**，可随时跳过
- 已有排班数据的老用户不会弹

### 12. 日历写入

- 把未来 30 天班次写入**你选的日历**（不新建日历），每条带提前提醒
- 再次写入只清理自己生成的事件，不动你手工建的事件

### 13. 签名与续签

- 读取安装包内描述文件，算出**真实到期时刻**（精确到分钟）
- 到期前 36 小时 / 6 小时各发一条**本地通知**提醒续签
- 设置里显示剩余天数（≤2 天变橙、过期变红）

### 14. 界面（「Warm Horology & Calm Precision」视觉设计）

- 自适应浅色 / 深色色板（浅色暖灰 `#F4F5F7` + 纯白细描边卡片；深色 `#0B0C10` + 曜石卡片）
- **动态光晕 Hero 卡**：顶部卡片随下一个班次颜色散发柔和光晕，搭配等宽圆体时钟数字
- **柔和浅底班次色块**：月历与班组矩阵普通日期使用 15% 浅底 + 彩色文字，今日与选中态用实心色块一眼定位；月度统计配比例分布色条
- **底部悬浮玻璃胶囊标签栏**：`matchedGeometryEffect` 平滑滑动高亮胶囊 + 轻触觉反馈；iOS 26+ 使用 Liquid Glass，iOS 17–25 自动回退 `.ultraThinMaterial` 毛玻璃
- 单日详情使用 4 列 × 2 行大按钮班次网格；设置页精简为 6 栏（排班 / 闹钟 / 偏好 / 日历 / 签名与续签 / 备份与重置）

---

## 三、工程结构

```
ShiftAlarm/
├── project.yml                    XcodeGen 工程定义（iOS 17.0+，bundle id com.example.ShiftAlarm）
├── Sources/
│   ├── ShiftAlarmApp.swift        入口 + 根视图（滑动胶囊标签栏、补排、天气刷新、启动写小组件快照）
│   ├── Plan.swift                 数据模型与排班引擎（含 effectiveUpcomingAlarms 统一计算天气提前量）
│   ├── PlanStore.swift            持久化（Codable + UserDefaults）
│   ├── AlarmService.swift         闹钟适配层（iOS 26+ AlarmKit / iOS 17–25 本地通知回退）
│   ├── LiveActivityManager.swift  实时活动管理（复用/清理/自动结束）
│   ├── WeatherService.swift       Open-Meteo 天气查询、不阻塞定位、超时回退、城市搜索与错误状态
│   ├── CityPickerView.swift       城市选择页（热门城市 + 搜索）
│   ├── DayMarks.swift             请假 / 加班 / 调休与分天备忘（按天存储）
│   ├── ChinaHolidays.swift        离线中国法定节假日、农历与近期节假日计算
│   ├── SwapLedger.swift           换班欠班账本（姓名/班组/方向/待还已还）
│   ├── ScheduleShareCard.swift    本月班表 3× PNG 长图导出与系统分享弹窗
│   ├── AnnualReportView.swift     年度排班盘点与 3× PNG 年度长图导出
│   ├── ShiftMemoConfig.swift      按天+按班次双层出门备忘存储与快捷编辑弹窗
│   ├── AppFont.swift              字号四档（全局字体缩放）
│   ├── OnboardingView.swift       首次启动三步引导
│   ├── WidgetBridge.swift         小组件快照写入（含未来 7 天一览 + 动态 App Group）
│   ├── SleepAdvice.swift          睡眠建议 + 睡前通知
│   ├── CalendarSync.swift         日历写入（EventKit，写入已有日历）
│   ├── SigningInfo.swift          读 embedded.mobileprovision + 掉签提醒
│   ├── SoundConfig.swift          闹钟音色配置（当前仅系统默认）
│   ├── GlassSupport.swift         Liquid Glass 封装（iOS 17–25 回退毛玻璃 + 辅助功能回退）
│   ├── CalendarView.swift         班表页（动态光晕 Hero 卡、快速年月跳转、滑动切月、节假日、长图分享）
│   ├── CrewsView.swift            班组页（合并头部控制卡、矩阵、同休查询、换班找人、换班账本）
│   ├── RulesView.swift            规律页（预设、循环编辑、班次时间、24h 第二闹钟与固定出门备忘）
│   ├── AlarmsView.swift           闹钟页（动态光晕总开关+一键备忘、常驻天气卡、睡眠建议、20秒测试、列表）
│   ├── QuickStartView.swift       快速排班向导
│   ├── DayDetailView.swift        单日详情（4×2 班次网格、顺手记换班、节假日徽标、标记与出门备忘）
│   ├── SettingsView.swift         精简 6 栏设置（排班含年度盘点/闹钟/偏好/日历/签名与续签/备份与重置）
│   ├── ShiftStopIntent.swift      闹钟停止时启动实时活动的 AppIntent
│   ├── PlanTransfer.swift         排班导入/导出（JSON）
│   ├── SyncLog.swift              补排记录
│   └── Theme.swift                自适应浅深色设计系统、Haptics、ShiftTag、HeroCardView（含备忘胶囊）
├── Shared/
│   ├── AppGroup.swift                     动态解析真实生效的 App Group（主 App 与 Widget 共用）
│   └── ShiftActivityAttributes.swift      主 App 与 Widget 共享的活动属性
├── Widget/ShiftAlarmWidget.swift          锁屏卡片 + 灵动岛（Live Activity）
├── Widget/HomeWidget.swift                桌面小组件（小/中5天/大7天，StaticConfiguration）
├── ShiftAlarm.entitlements                App Group（com.apple.security.application-groups）
├── Widget/ShiftAlarmWidget.entitlements   Widget 的 App Group
└── Sounds/                        （空；自定义音色已移除）
```

### 数据模型要点

- **周期循环**：`pattern: [ShiftKind]` + `anchor`（循环起始日）+ `crews` / `myCrew`；某天班次 = `pattern[(daysBetween(anchor, date) + myCrew × stride) mod len]`
- **手动覆盖**：`overrides[日期] = ShiftKind`，只作用于自己班组
- **闹钟排程**：`upcomingAlarms` 展开未来 30 天 → 每个闹钟带唯一 key（日期 | 班次 | 时间 | 音色 | 天气提前量）→ `booked[key] = UUID`
- **重排触发**：`Plan.signature` 变化（改规律/班组/班次时间/总开关/覆盖）或天气提前量变化时重新同步

---

## 四、构建

### GitHub Actions（推荐，无需 Mac）

`.github/workflows/build-ipa.yml`：

1. 检出代码 → `brew install xcodegen ffmpeg`
2. 若 `VoiceSources/*.mp3` 存在则转成 `.caf`（截 25 秒）
3. `xcodegen generate` → `xcodebuild -configuration Release`（不签名）
4. 打包 `Payload/` 为 `ShiftAlarm-unsigned.ipa`
5. 上传 artifact + **自动发布 GitHub Release**（tag 为 `v<版本号>`）

Actions 页面 → 运行工作流；产物在 Releases 与 Artifacts 两处都有。

### 本地 macOS

```bash
brew install xcodegen
cd ShiftAlarm
xcodegen generate
./build-unsigned-ipa.sh
```

### Windows 本地构建装机（xcross）

可使用 [xcross](https://github.com/arxdeus/xcross) 在 Windows 上直接编译、签名并推送至真机 iPhone（需 Swift 6.4+、LLVM 20+、`Xcode.xip` 抽取的 Darwin SDK 及本地生成的 `ShiftAlarm.xcodeproj`；Widget 扩展需链接 `-Wl,-e,_NSExtensionMain`）。

---

## 五、版本历史

| 版本 | 主要内容 |
| --- | --- |
| v0.1 | 原型 + iOS 工程骨架（SwiftUI + AlarmKit），五班三倒 |
| v0.3 | 快速排班向导、单日详情改日期 |
| v0.4 | 签名面板与掉签通知、日历写入带提醒 |
| v0.5 | 排班导入导出、同步日志 |
| v1.0 | 「清除所有系统闹钟」 |
| v1.1 | 掉签提醒确认反馈、清空记录二次确认 |
| v1.2 | 下一个闹钟语义修正、日历字号、整月三块十天、学班第二闹钟 |
| v1.3 | 自定义闹钟音色（5 首歌打包为 caf） |
| v1.4 ~ v1.5 | 自动挑选歌曲高潮段（按能量分析） |
| v1.6 | 实时活动倒计时修复、自动结束、手动关闭入口 |
| v1.7 | 换音色强制重排闹钟 |
| v1.8 | HIG 改版：字号、触控、间距、对比度 |
| v1.9 ~ v1.10 | Liquid Glass 控制层、自绘浮动标签栏 |
| v1.11 | 修复日期详情「完成」被玻璃层拦截 |
| v1.12 | 天气联动、睡眠建议、班组对照增强 |
| v1.13 | 移除仓库内歌曲（改回系统默认音）、README 完善 |
| v1.14 | 城市天气（定位+手动）、6 个新模板、自定义班次 3 槽位、请假/加班/调休、桌面小组件、字号四档、新手引导 |
| v1.15 | 修 5 个真机问题：底部安全边距、睡眠建议改为按「下一个上班闹钟」推算、班次名随模板刷新、标签栏拦截点击、护士模板自带班次定义 |
| v1.16 | App Group 打通：CI 打包写入 entitlements、设置里加小组件诊断、WidgetBridge 兜底 |
| v1.17 | 套用标准模板（五班三倒等）时自动恢复早/中/夜/学/休命名；班次设置加「恢复默认班次」；自定义班次可编辑 |
| v1.18 | 小组件诊断加强：App Group 改用容器路径判断、显示容器路径、占位文案区分「App Group 未生效 / 没数据」 |
| v1.19 | 小组件改为 AppIntent 自配置（模板 + 班组 + 起始日），无共享数据也能自己算；有快照时优先用快照 |
| v1.20 | 应用改名「倒班助手」、换新图标（深色渐变 + 品牌橙表盘 07:30） |
| v1.21 | 小组件新增「今天是什么班」对齐参数，设置页给出配置参考（模板/班组/起始日） |
| v1.22 | 城市选择页支持搜索（热门 40 城 + Open-Meteo 地理编码，300ms 防抖） |
| v1.23 | 中文城市搜索补 OSM Nominatim（Open-Meteo 搜不到「余杭」等区县） |
| v1.24 | 修「闹钟不响」：同步时用系统实际闹钟列表校准 booked，重装后自动补排 |
| v1.25 | 兼容 iOS 17+（AlarmKit 弱链接 + 通知回退、毛玻璃回退）；小组件改 `StaticConfiguration` + 动态 `AppGroup`；设置菜单精简为 6 栏；天气常驻可刷新卡片并修定位阻塞；修复 6 项逻辑/统计 Bug；全套「Warm Horology & Calm Precision」UI 视觉改版 |
| v1.26 | 新增 7 项实用功能与真机修复：离线中国法定节假日/农历与近期节假日卡；同休查询（周末双休/其他班组）；一键导出本月班表 3× PNG 长图（修复 `LazyVGrid` 与 `.sheet` 空图问题）；独立换班账本（支持姓名/班组与「我欠对方/对方欠我/互相对调」方向）+ 单日简短备注；小组件升级中号 5 天条与新增大号 7 天一览；月历左右滑动切月；班次时长支持 1–24 小时与全 24 小时第二闹钟（夜班晚间闹钟落在前一天晚上） |
| v1.27 | 新增 4 项便捷功能并优化备忘体验：点击月历标题快速跳转任意年月；设置内新增「年度排班盘点」与 3× PNG 年度长图导出；单日详情改班后一键「因换班调整？顺手记一笔」；「出门备忘」升级为分天 + 按班次双层合并提醒，首页与闹钟页顶部大卡片及闹钟列表每行均可一键添加/编辑 |
| v1.28 | 修复「闹钟莫名其妙响（孤儿/残留闹钟）」5 项核心问题并升级多闹钟：同步逻辑改为串行合并执行（杜绝并发竞态写坏 `booked`），每次同步自动清理系统里未登记的残留闹钟并校验触发时刻；修复恢复默认/导入备份不撤旧闹钟、首次引导抢跑排默认闹钟、第一闹钟过点后误删当天后续闹钟；每个班次升级支持最多 **3 个闹钟**（主闹钟 + 第二/第三闹钟，备份同步支持）；设置页新增「系统闹钟明细」逐条核对与一键清理残留；班组页切班与规律页套预设增加确认防误触 |

---

## 六、已知限制

- **免费 Apple ID**：签名 7 天，需 SideStore 续签或电脑重签；最多同时 3 个 App
- **自定义闹钟音色**：已从公开仓库移除歌曲；如需恢复，把 mp3 放入 `ShiftAlarm/VoiceSources/` 并重新出包（或放回后提交到私有仓库）
- **天气**：只影响「次日」闹钟；接口失败按无预警处理
- **实时活动**：系统限制最长约 8 小时；下班后由 App 逻辑或系统收掉
- **iCloud 同步**：未实现，数据存在本机

## 七、隐私

- 排班数据仅保存在本机 `UserDefaults`
- 天气查询只发送所选城市或定位坐标到 Open-Meteo，不携带账号信息
- 不收集任何用户数据

---

## 八、原型

`prototype/shift-alarm-prototype.html` 是纯静态 HTML/CSS/JS 交互原型，可直接双击打开：

```
prototype/shift-alarm-prototype.html?theme=light&view=crew&crew=month
```

常用参数：`theme`（light/dark）、`view`（crew/rule/alarms）、`panel`（settings/day/quick）、`master=0`（关闭总开关）、`moffset=1`（整月翻到下个月）。
