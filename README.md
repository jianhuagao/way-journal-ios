# Way Journal for iOS

Way Journal 的原生 iOS 版：Swift + SwiftUI，iOS 26 及以上，全程离线，数据只存本地。

- 无 Web 控件、无联网请求、无账号登录
- 数据格式与 [way-journal](https://github.com/jianhuagao/way-journal) Web 版一致，JSON 可双向导入导出
- 行程、油量、油费记录，多车辆管理，逻辑与 Web 版保持一致，界面为原生重写

## 开发

用最新正式版 Xcode 打开 `WayJournal.xcodeproj` 即可。CI（GitHub Actions，macOS + 最新 Xcode）会在每次推送到 `main` 时做模拟器构建并跑测试。

> 状态：骨架已就绪，完整功能正在实现中。
