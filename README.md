# Way Journal for iOS

Way Journal 的原生 iOS 版：Swift + SwiftUI，iOS 26 及以上，全程离线，数据只存本地。它是 [way-journal](https://github.com/jianhuagao/way-journal) Web 版的原生重写：逻辑与数据格式与 Web 版一致，界面全部按原生规范重做。

## 功能

- **插画首页** 随时段和季节切换海岸、晨雾、月夜和山道，也可在设置中固定场景或使用自己的背景。点续航打开车辆详情、本月对比与热力图，点上次行程查看小票。
- **行程小票** 保存里程大于零的新行程后自动出单，可下拉撕下、存图或分享。设置可关音效和自动弹出。备注默认隐藏，点右上角备注按钮才会印出摘要。分享图包含日期、时间和里程表读数。
- **行程票夹** 点流水页左上角或首页车辆菜单进入。按车辆从现有行程即时生成，编辑或删除后自动重算。编号是本车行驶记录的时间顺序。月度长票和年度纪念册随本期记录更新，不含初始历史金额。单程至少 10 km 且耗油大于零的行程可参与油耗新低比较，每累计记录 1,000 km 盖纪念章，单程满 100 km 使用山道主题。插画不代表实际地理位置。
- **分析** 支持本月、上月、近一年和全部记录。展示百公里油费、油耗与用油单价的影响、购油加权均价，以及可点选的油耗、百公里成本和成交单价趋势。
- **记录**：初始数据录入（历史加油总花费、油价估算）、行程录入（剩余油量升数/百分比两种偏好，或直接录入此次百公里油耗反推剩余油量）、中途加油（自动生成关联加油记录）、实时计算预览与高油耗警告
- **流水**：行程 / 加油分段列表，按今天 / 本周 / 更早分组，可展开详情，油耗与油价异常标记；最新记录可编辑或删除（与 Web 版一致，非最新记录不可删，避免历史油量油费失算）；可单独新增加油记录
- **多车辆**：切换、新增（油箱容量创建后不可修改）、备份当前车辆、删除车辆（至少保留一辆）、改名、油量录入偏好
- **数据**：导出全部 JSON / 导出当前车辆 / 系统分享、从文件导入为新车、粘贴 JSON 导入、查看当前车辆源数据。导入永不覆盖现有数据
- 深色模式、动态字体、VoiceOver、减少动态效果、触感反馈、Liquid Glass 界面

## 数据格式与本地存储

与 Web 版完全一致，一份 JSON：

```jsonc
{
  "activeVehicleID": "…",
  "vehicles": [
    {
      "settings": { "id": "…", "carName": "我的汽车", "tankCapacity": 50,
                    "fuelInputPreference": "liters", "initialSnapshot": null,
                    "createdAt": "…", "updatedAt": "…" },
      "trips": [ /* TripRecord */ ],
      "fuelRecords": [ /* FuelRecord */ ]
    }
  ]
}
```

- Web 版导出的 JSON 可直接导入本 App，本 App 导出的也可导回 Web 版；旧版单车辆格式（无 `vehicles`）同样可导入
- 导入时按 Web 版同一套规则修复异常字段（默认值、油箱容量下限、丢弃缺 id/日期的记录等）
- 数据保存在 App 的 Application Support 目录（`WayJournal/store.json`），原子写入，每次保存保留上一份为 `store.backup.json`；主文件损坏时自动从备份恢复并保留损坏文件
- 无联网、无账号、无 Web 控件。Web 版的登录密码与 Cloudflare D1 同步在本版中不存在

油量与油费的计算（加权平均油价、油箱剩余油费追踪、初始快照、中途加油按日期归入行程区间等）与 Web 版 `lib/fuel-calculation.ts` 逐条对应，校验提示文案也保持一致。

## 开发

需要最新正式版 Xcode（iOS 26 SDK）。打开 `WayJournal.xcodeproj` 即可运行；工程使用同步文件夹结构，`WayJournal/` 与 `WayJournalTests/` 下的文件自动纳入对应 target。

- 最低系统：iOS 26；Bundle ID：`com.jianhuagao.wayjournal`
- 真机运行：在 Xcode 的 Signing & Capabilities 里选择自己的 Team 后 Run；或 Archive 后用自己的证书/侧载方式安装。CI 产物为未签名构建
- CI（GitHub Actions，macOS 26 + 最新 Xcode）在每次推送到 `main` 时做模拟器构建并运行 Swift Testing 单元测试
- 核心逻辑（模型、油耗计算、数据修复、统计、持久化）是纯 Foundation 代码，位于 `WayJournal/Core/`，可在无 SwiftUI 的环境单独编译测试

## 目录

```
WayJournal/
  WayJournalApp.swift      App 入口
  ContentView.swift        五个 Tab 与通知 Toast
  JournalStore.swift       @Observable 状态 + 本地持久化调度
  Core/                    纯逻辑：Models / FuelCalculation /
                           DataNormalization / Statistics /
                           StoreOperations / Persistence / Formatters
  Views/                   Dashboard / Reports / Record / History /
                           Settings / DesignSystem
WayJournalTests/           Swift Testing 单元测试
```
