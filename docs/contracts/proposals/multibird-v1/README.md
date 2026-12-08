# multibird-v1 增量协议工作目录

当前阶段：MB0 App 侧规则和交接材料完成；后端源码/模型基线与联合评审待补。协议仍为草案。未部署不妨碍准备 MB1，后端也可先给离线真实模型输出。

- [MB0 决议与操作说明](../../../implementation/MB0-多鸟识别规则决议与基线-2026-12-08.md)
- [后端交接清单](../../../implementation/MB0-后端交接清单-2026-12-08.md)
- [本地基线](mb0-baseline.json)、[10 状态矩阵](mb0-state-matrix.json)、[37 个设计文件指纹](mb0-design-manifest.json)
- [后端资料空模板](mb0-backend-handoff.template.json)：复制后填写，保留空模板。
- [本次检查结果](mb0-readiness.latest.json)：本地完成与后端缺项分别报告。

上一轮待评审的 [OpenAPI 草案](../../../../outputs/项目4多鸟识别实施方案_20261208/multibird-v1.openapi.draft.json)与 [fixtures 草案](../../../../outputs/项目4多鸟识别实施方案_20261208/multibird-v1.fixtures.draft.json) 仍是 MB1 输入，不是冻结协议。本目录 MB0 资料优先说明业务决议，具体字段、状态、路径、上限及评分映射须在 MB1 审查这些草案后定稿。

旧 `birdbox-v1@1.0.0` 的 OpenAPI、Schema、fixture 和历史基线保持原状。新扩展不能通过改旧契约绕过兼容；本地就绪检查会核对这些文件的 SHA256。

```powershell
dart run tool/acceptance/mb0_multibird_readiness.dart --verify-design
dart run tool/acceptance/mb0_multibird_readiness.dart --joint
```

默认检查本地资料；`--joint` 检查当前后端资料，空模板会以退出码 2 返回缺项。`--handoff <路径>` 指定已填写副本，`--report <路径>` 保存结果。`--verify-design` 需要能访问记录中的桌面设计源目录，其他电脑可不带此选项。此工具不访问网络、不部署、不读取凭证，不把文档完整性当作真实 API 联调成功。
