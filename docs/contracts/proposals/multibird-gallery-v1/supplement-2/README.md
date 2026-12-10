# 多鸟分类补充 2：首页全链路

补充 2 接入生产 App 的分类按钮、查询适配、视图恢复和复制选择。沿用 [补充 1 协议](../supplement-1/PROTOCOL.md)，线协议和接口路径不变；补充 1 的制品及历史回执保持原样。

- [实施回执](../../../../implementation/多鸟分类-补充2-首页全链路实施回执-2026-12-10.md)
- [实施配置](implementation-profile.json)、[机器回执](execution-receipt.json)、[制品指纹](artifact-manifest.json)
- [后端已有交付说明](../../../../implementation/多鸟分类-补充1-后端筛选与计数交付说明-2026-12-10.md)

数据路径：相册查询 → `MultibirdGalleryRepository` → 新能力下的显式头 GET，或旧 N3 的全项目扫描 → 同版本摘要核对 → `GalleryCubit` → 原照片网格。其他分类委托原照片仓储。照片与逐鸟目标仍是不同层级。

复制路径：全量枚举或显式照片选择 → 项目版本核对 → 原 copy-assets 的 file_id/asset_id 映射及 manifest_revision → 现有分块选择会话封存 → 原 selected_assets 预检/确认。不存在新的多鸟复制任务接口，也不会把一次性多鸟选择转成持续复制订阅。

```powershell
flutter test --no-pub test/bird_companion/features/gallery/mgc2_repository_test.dart test/bird_companion/features/gallery/mgc2_api_test.dart test/bird_companion/features/gallery/mgc2_gallery_widgets_test.dart test/bird_companion/features/copy/mgc2_photo_selection_test.dart
flutter test --no-pub
flutter analyze --no-pub
dart run tool/contracts/verify_multibird_gallery_contracts.dart
```

补充 1 默认校验验证历史契约，不表示当前批次尚未实现首页；最新运行状态以本目录回执为准。补充 2 已有运行代码，所以不再使用补充 1 的 `--check-runtime-baseline` 作为当前门禁。

真实后端、盒子和目标盘未在本批联调，运行测试使用明确的合成输入。接续补充 3 做演示及真实数据验收；原 MB9 的部署/发布验证仍保留。
