# multibird-v1 增量协议工作目录

相册“多鸟”分类补充 3：[本地演示与验收回执](../../../implementation/多鸟分类-补充3-本地演示与验收交付回执-2026-12-10.md)。用户明确先完成本地交付；真实盒子、Android 与目标盘仍按复测清单待验收，未改写前两批历史证据。

相册“多鸟”分类补充 2 的运行接入入口：[首页全链路回执](../../../implementation/多鸟分类-补充2-首页全链路实施回执-2026-12-10.md)、[本批目录](../multibird-gallery-v1/supplement-2/README.md)。补充 1 保留为规则/契约历史记录，当前 UI 接入状态由补充 2 回执说明。

相册“多鸟”分类追加工作独立记录于 [multibird-gallery-v1](../multibird-gallery-v1/README.md)。补充 1 为规则与增量协议，不修改本目录历史冻结契约；首页分类全链路由补充 2 接续。

当前阶段：MB7 App 重识别/事件恢复、并发和资源预算，以及 MB8 复制/持续复制/元数据确认保护已落地；MB3–MB6 功能保留。2026-12-09 用户授权由 App 侧确认接口与字段，按 [实施配置](mb2/implementation-profile.json) 继续开发，不以等待后端联合签署作为 App 开发前置条件。真实盒子、模型/DB、目标盘导出和发布证据属于 MB9，尚未用本地测试替代。

当前入口：[MB3 实施回执](../../../implementation/MB3-多鸟识别只读界面实施回执-2026-12-09.md)、[MB3 机器回执](mb3/execution-receipt.json)、[MB2 实施回执](../../../implementation/MB2-App数据接入实施回执-2026-12-09.md)、[盒子端必须交付的一份说明](../../../implementation/MB2-盒子端必须交付的接口与数据-2026-12-09.md)。提供的 china_v8 报告已说明存在逐鸟算法输出；真实 API 适配、入库和设备联调仍需后端交付，不能以本地测试替代。

MB4 入口：[在线修改实施回执](../../../implementation/MB4-逐鸟在线修改实施回执-2026-12-09.md)、[机器回执](mb4/execution-receipt.json)、[盒子端 N2 / N4 联调说明](../../../implementation/MB4-盒子端N2与N4联调交付说明-2026-12-09.md)。N2 / N4 沿用既定路径，原请求和回执独立记录；MB4 不自动进行逐鸟离线重放，后续 MB5 接续。

MB5 入口：[离线同步与回滚实施回执](../../../implementation/MB5-逐鸟离线同步与回滚实施回执-2026-12-09.md)、[机器回执](mb5/execution-receipt.json)。独立日志原子升级为 v2，同设备写入通过冻结项目锁之外的增量适配层串行；未发送可取消，已发送先确认回执，已同步撤销使用新 N2 补偿。没有新增后端路径，真实联调仍复用 MB4 说明；下一批为 MB6 相册摘要。

MB6 入口：[相册摘要与入口回执](../../../implementation/MB6-相册摘要与入口联动实施回执-2026-12-10.md)、[机器回执](mb6/execution-receipt.json)、[N3 后端交付说明](../../../implementation/MB6-盒子端N3摘要联调交付说明-2026-12-10.md)。沿用既定 N3，只读查询不入写队列；一张照片仍为一个选择项，项目和照片版本匹配后才显示摘要。

MB7 入口：[重识别、事件与性能回执](../../../implementation/MB7-重识别事件与性能实施回执-2026-12-10.md)、[机器回执](mb7/execution-receipt.json)。MB8 入口：[复制、持续复制与元数据回执](../../../implementation/MB8-复制持续复制与元数据实施回执-2026-12-10.md)、[机器回执](mb8/execution-receipt.json)。两批后端所需实测和导出交付集中在[同一份说明](../../../implementation/MB7-MB8-后端联调与导出交付说明-2026-12-10.md)，没有另起复制接口。

MB2 采用 MB1 的 [协议说明](mb1/PROTOCOL.md)、[OpenAPI](mb1/multibird-v1.openapi.json)和 [Schema](mb1/multibird-v1.schema.json)。[联合签署空模板](mb1/mb1-signoff.template.json)保留原历史状态；App 侧实施选择由用户本次授权记录。联合资料门继续报告真实外部缺项，用于后续证据核对，不阻塞本轮 App 数据层实施。

- [MB0 决议与操作说明](../../../implementation/MB0-多鸟识别规则决议与基线-2026-12-08.md)
- [后端交接清单](../../../implementation/MB0-后端交接清单-2026-12-08.md)
- [本地基线](mb0-baseline.json)、[10 状态矩阵](mb0-state-matrix.json)、[37 个设计文件指纹](mb0-design-manifest.json)
- [后端资料空模板](mb0-backend-handoff.template.json)：复制后填写，保留空模板。
- [本次检查结果](mb0-readiness.latest.json)：本地完成与后端缺项分别报告。

上一轮 [OpenAPI 草案](../../../../outputs/项目4多鸟识别实施方案_20261208/multibird-v1.openapi.draft.json)与 [fixtures 草案](../../../../outputs/项目4多鸟识别实施方案_20261208/multibird-v1.fixtures.draft.json) 保留为历史输入。当前 App 实施配置为 `multibird-v1@app-20261209.1`，线协议仍为 `multibird-v1`；具体模型策略、上限和真实来源通过能力声明及后端实际数据提供，不从设计数字推断。MB0/MB1 的交付校验记录保留各自历史快照，不回填成已部署或已实机验证。

旧 `birdbox-v1@1.0.0` 的 OpenAPI、Schema、fixture 和历史基线保持原状。新扩展不能通过改旧契约绕过兼容；本地就绪检查会核对这些文件的 SHA256。

```powershell
dart run tool/acceptance/mb0_multibird_readiness.dart --verify-design
dart run tool/acceptance/mb0_multibird_readiness.dart --joint
dart run tool/contracts/verify_multibird_contracts.dart
dart run tool/contracts/verify_multibird_contracts.dart --require-joint
```

默认检查本地资料；`--joint` 检查当前后端资料，空模板会以退出码 2 返回缺项。`--handoff <路径>` 指定已填写副本，`--report <路径>` 保存结果。`--verify-design` 需要能访问记录中的桌面设计源目录，其他电脑可不带此选项。此工具不访问网络、不部署、不读取凭证，不把文档完整性当作真实 API 联调成功。
