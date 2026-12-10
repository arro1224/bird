# 多鸟分类补充 3：本地演示与验收交付

用户于 2026-12-10 明确选择“尚未准备，先完成本地演示和验收交付”。本批完成回环 HTTP 验收、生产页面的已核验快照预览和只读复测工具；真实盒子、模型准确性、Android 实机和目标盘验证保持待验收。

- [实施回执](../../../../implementation/多鸟分类-补充3-本地演示与验收交付回执-2026-12-10.md)
- [后端及实机复测清单](../../../../implementation/多鸟分类-补充3-真实盒子复测交付清单-2026-12-10.md)
- [演示预览](../../../../../outputs/多鸟分类_补充3_验收_20261210/验收预览.html)
- [机器回执](execution-receipt.json)、[制品指纹](artifact-manifest.json)

线协议继续沿用补充 1，运行代码继续沿用补充 2。没有修改原模拟盒子、MB0/MB1 冻结文件或补充 1/2 的历史制品。新增 lab 只在 127.0.0.1 监听，使用合成契约数据，不生成真实模型结果，也不写复制目标盘。

```powershell
flutter test --no-pub test/bird_companion/features/gallery/mgc3_http_acceptance_test.dart test/bird_companion/features/gallery/mgc3_preview_test.dart
$env:BIRDBOX_ACCEPTANCE_TOKEN='synthetic-lab-session'
dart run tool/acceptance/multibird_gallery_lab_server.dart --self-check
```

需要人工查看网络演示时，可运行 `dart run tool/acceptance/multibird_gallery_lab_server.dart --port 18743`；`--n3-only`/`--legacy` 切换旧能力。Ctrl+C 关闭。其演示会话值不是设备凭证；真实令牌不写进命令行参数、日志或交付文件。
