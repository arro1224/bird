# 相册“多鸟”分类增量协议

2026-12-10 补充 1 完成规则与协议选择；本目录与原 `multibird-v1` 分开版本化。首页按钮、查询适配、缓存和复制联动属于补充 2。本地样例不是模型实测或后端部署证据。

- [协议及行为边界](supplement-1/PROTOCOL.md)
- [OpenAPI](supplement-1/multibird-gallery-v1.openapi.json)、[JSON Schema](supplement-1/multibird-gallery-v1.schema.json)
- [实施配置](supplement-1/implementation-profile.json)、[兼容矩阵](supplement-1/compatibility-matrix.json)
- [后端交付说明](../../../implementation/多鸟分类-补充1-后端筛选与计数交付说明-2026-12-10.md)
- [实施回执](../../../implementation/多鸟分类-补充1-规则与增量协议实施回执-2026-12-10.md)
- [制品指纹](supplement-1/artifact-manifest.json)、[机器回执](supplement-1/execution-receipt.json)

接口按用户授权由 App 侧确定，不需要后端再次命名才能进行补充 2。真实盒子是否支持，只以能力声明及实际联调结果为准。

```powershell
dart run tool/contracts/verify_multibird_gallery_contracts.dart
flutter test --no-pub test/contracts/multibird_gallery_contract_validation_test.dart
```

补充 1 交付时另加 `--check-runtime-baseline`，核对本批未改 App 源码。该选项是本批历史证据，补充 2 开始改运行代码后不应继续作为门禁；默认校验只冻结本目录补充 1 制品及其原契约依赖。
