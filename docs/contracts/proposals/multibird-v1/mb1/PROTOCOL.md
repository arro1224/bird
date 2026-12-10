# multibird-v1 MB1 App 侧协议草案

版本：`0.2.0-app-draft.1`。日期：2026-12-08。状态：**App 侧协议草案与样例已落地，后端联合签署待补；未部署。** 本地验证完成情况见 `mb1-validation.latest.json`，`mb1-artifacts.json` 固定本次待评审文件指纹，不代表双方冻结。

依据：[MB0 决议](../../../../implementation/MB0-多鸟识别规则决议与基线-2026-12-08.md)、[后端资料清单](../../../../implementation/MB0-后端交接清单-2026-12-08.md)。本轮只实现契约、校验和测试，不将新接口接入 App 或 mock HTTP 服务。

## 文件及使用顺序

1. 本文：业务、身份、状态、事务与兼容规则。
2. [OpenAPI 3.1](multibird-v1.openapi.json) 与 [JSON Schema 2020-12 定义包](multibird-v1.schema.json)：R0/N1–N4、参数、包装、错误及 DTO。相对 `$ref` 指向同目录定义包，离线可解析。
3. [兼容矩阵](compatibility-matrix.json) 与 [样例清单](../../../../../test/contracts/multibird-v1/fixture-manifest.json)、[正反样例和状态转移](../../../../../test/contracts/multibird-v1/fixtures.json)。全部是合成契约测试数据，不是模型/盒子实测。
4. [联合签署空模板](mb1-signoff.template.json)：复制后填写，绑定当前指纹清单及 MB0 后端真实资料，保留空模板。

旧 `birdbox-v1@1.0.0` 的 OpenAPI、Schema、fixture、历史基线保持原样。本目录替代先前输出目录的 `0.1.0-draft` 作为下一轮评审输入；历史文件和 MB0 回执保留原记录。

## 接口与共用约束

| 标识 | 方法 / 路径 | 数据定义 / 作用域 |
|---|---|---|
| R0 | `GET /api/v1/recognition-capabilities` | 复用既有能力接口；仅新增 `data.multibird` 能力对象，原 data 字段保持开放 |
| N1 | `GET /api/v1/files/{fileId}/bird-recognition` | `{data: Snapshot}`；同一次一致读得到全目标、照片级信息和版本 |
| N2 | `POST /api/v1/files/{fileId}/bird-recognition/subjects/{subjectId}/decision` | `SubjectDecisionRequest` → `{data: DecisionReceipt}`；仅当前目标人工鸟种 |
| N3 | `POST /api/v1/projects/{projectId}/bird-recognition-summaries/query` | `SummaryQuery` → `{data: SummaryPage}`；只读批量查询，不进入离线写队列 |
| N4 | `GET /api/v1/files/{fileId}/bird-recognition/history` | `{data: HistoryPage}`；逐鸟历史，沿用旧照片历史接口提供照片级历史 |

共用 Bearer 鉴权、`X-Api-Version: v1` 和既有设备会话。所有 ID 是不透明字符串；客户端逐路径段 URI 编码，服务端不能以文件路径解释 ID。成功统一 `data` 包裹；错误使用顶层 `error_code/error_message`，可带 `retryable/details`。未知错误按普通失败处理，不能丢草稿或当作无鸟。

新增快照、请求和回包严格禁止未定义字段；R0 原有包装及 data 开放，认识的 `multibird-v1` 对象严格校验。缺失/null/不认识的协议版本只使多鸟扩展不支持，不破坏原有能力。子能力独立控制功能；`subject_decision=true` 必须同时支持 snapshot。界面没有对应能力时不显示可成功执行的操作。

N2 必须有 `X-Idempotency-Key`，长度 1..128。如已有网络层同时发送 `Idempotency-Key`，两者必须相同，否则 400。N3 是只读 POST，不要求幂等键，不持久化、不重放为修改；既有网络层附带键时服务端可忽略它。

## 身份、计数和状态

- 对象身份为设备 + 项目 + 照片 + `recognition_revision` + `subject_id`；`display_ordinal` 只是正整数展示编号，可有间隔，不能当数组位置或持久键。
- 同一 revision 目标 ID 与主鸟固定。数组可以重排；选中状态按 ID 保留。真正重新检测/识别产生新 revision，禁止按编号继承人工决定或草稿。
- `candidate_count == subjects.length`，计数包含过小/模糊过滤目标。`total_detected_count` 与 `truncated` 必须明确：未截断时 total 等于 count；已截断时 count > 0，total 若已知必须大于 count，未知为 null。UI 对截断明确提示，不能声称全部结果。
- `primary_subject_id` 为 null 或当前快照中某目标 ID。全部目标过滤时可以没有主鸟；客户端不自行按面积/概率推断。
- 检测状态为 `pending/processing/completed/failed`。本草案中非 completed 的当前检测结果没有权威目标或评分，使用空 subjects 和 count=0；这表示尚无当前结果，**只有 completed 且 count=0 且未截断才表示未检测到鸟**。已有上一版缓存可保留，但不得当成本 revision 当前结果。
- 完成检测后的每个目标独立分类：`classified` 有非空 Top-K、模型版本、`high/medium/unknown` 判定；`skipped` 有 `too_small/blurred` 原因且候选为空；`pending/processing/failed` 无候选、判定和过滤原因。概率为 0..1，按概率降序，候选不重复；不要求 Top-K 凑满或概率合计恰好为 1。
- 高/中/低阈值由真实模型策略决定，记录 `classification_policy_version`。样例中的 16 个目标上限、鸟种和概率不是已确认的生产参数。后端给出上限和截断策略后再联合冻结。

## 坐标与评分

`source_image` 尺寸是 EXIF 转正后的原图尺寸，`orientation_applied=true`，`coordinate_space=upright_original_normalized`。`bbox.x/y/width/height` 为此原图归一化坐标，宽高 > 0，框不能越界。后端实际原格式及 EXIF 处理记录由 MB0 原图/原始输出/映射核对资料提供，不能只交画过框的截图。App 后续使用同一 contain/缩放矩阵显示图片、框、点击与裁剪；本批不更改旧渲染器。

`photo_score` 是照片级可空对象，包含 `value/scale_max/source/policy_version/derived_from_subject_id`。value ≤ scale_max 且 scale_max > 0；如果来源依赖某目标，该 ID 必须是当前主鸟；整图独立来源则为 null。未知来源/尺度不发送虚构分数，整个 photo_score 为 null。人工评分仍走旧照片接口，不进入逐鸟对象。切换或修正非主鸟不改变照片评分，人工修正也不改原始 AI 概率。

真实评分尺度和旧 8.7 等值含义仍待后端确认。不得把设计置信度乘 5 当作真实画质模型，也不得自动将旧值除二。本批显式来源样例仅验证协议能携带有来源的值。

## 逐鸟保存与事务

N2 请求必须同时携带 `expected_recognition_revision`、`expected_subject_version`、`expected_photo_version`、`user_species_id` 和 `user_species`。本增量接口采用完整替换当前人工鸟种的语义：

| 意图 | user_species_id | user_species |
|---|---|---|
| 选择词典 | 词典 ID | 对应规范名称；后端核对 ID/名称组合 |
| 自由文本 | null | 非空、去首尾空白的名称，最多 256 字符 |
| 恢复 AI | null | null |

ID 非空但名称为空非法；任意一个字段省略也非法。这样可以避免自由文本修改后保留旧词典 ID。旧照片 Patch 的“省略保持”语义仍保持原样。逐鸟请求不接收 `user_tags/user_score/keep_state/recognition` 等照片或 AI 字段。

服务端写入顺序：

1. 鉴权并核对当前主体对该设备/项目/照片的访问权限。
2. 在设备 + 认证主体/客户端 + 操作命名空间内查幂等键；请求指纹含 HTTP 方法、解码后的资源身份和规范化 JSON 请求体。同键同体返回第一次不可变回执；同键异体/其他资源冲突，返回 `IDEMPOTENCY_KEY_REUSED`，不得泄露其他主体回执。
3. 首次意图才检查当前 revision、对象/照片版本、目标可写状态、词典与名称。第一版只允许 `classified` 对象编辑，包括 unknown/低可信结果；过滤或分类未完成目标只读。
4. 一个数据库事务写人工层、逐鸟历史、对象版本、快照版本、照片版本、项目版本和约定的主鸟兼容人工投影。当前事务各相关版本增加一次；不改其他目标原始 AI、主鸟、框、照片评分、标签、保留或复制选择。失败全部回滚。
5. 持久保存幂等回执后返回 `applied=true/operation_id/snapshot`。operation_id 是稳定回执身份，不要求等于请求幂等键。回执快照反映提交时状态，重复请求不再次增加版本或历史。

超时后同键同体重放；不能换键或把旧体换成新版本。若原写入已提交、随后重识别，同键仍返回原提交回执，不能先以当前 revision 拒绝原意图。客户端不能用旧回执覆盖已知更新 revision，应保存回执并重新读取 N1。只有未提交意图碰到新 revision 才返回 `REVISION_CHANGED`，保留草稿待用户重新确认。

事务样例校验使用“服务端提交前一致快照”检查各版本 +1。客户端先前读到的项目版本可能已被其他照片更新；回执项目版本应直接采用权威值，不能假定永远等于客户端缓存 +1。

照片标签在既有面板单独保存。App 后续逐鸟日志用独立版本化命名空间，与照片写入共享项目锁，旧版本不把未知类型重放成 `updateReview`。缓存/同步实现分别属于 MB2/MB5。

## 相册摘要与历史分页

N3 请求 1..60 个唯一 file_id 和 `expected_project_version`，与项目列表同一作用域。服务端在一致项目版本读取；版本不同返回 `409 PROJECT_SNAPSHOT_CHANGED`，不混合新旧结果。每个请求 ID 恰好返回一个结果，不隐藏额外分页；不属于该项目或已不存在的 ID 返回 `not_found`，不得带其他项目的元数据；整批权限不足返回 403。

`ready` 摘要有照片/快照/revision 版本和准确目标数（含过滤目标），截断计数规则与 N1 一致。`legacy/pending/processing/failed/not_found` 的目标数、主鸟、快照/revision 等多鸟信息为 null，不能伪造零。not_found 的 photo_version 也为 null，其余状态有照片版本。App 只把匹配列表 photo_version 的摘要贴到卡片；版本变更重新拉取。当前全局筛选、待审照片数、批量审阅和复制口径仍按照片/主鸟。

N4 查询参数 `after_event_seq` 默认 0、`page_size` 默认 50（1..100）、`through_event_seq` 可选。第一页固定当时该照片事件高水位 through；后续页传相同 through，读取 `(after, through]`。事件序号严格递增、ID/operation_id 不重复，事件注明当时 subject_id、编号、revision、人工前后值、相关版本和带时区时间，不依赖当前照片目标仍存在。

`next_event_seq` 为本页最后事件序号，空页保持请求 after。`has_more=true` 时页面非空且 next < through；后续新事件不混入已固定分页窗口。游标过期返回 410，不能伪装成空历史。切换照片/设备时丢弃旧请求结果，重跑后历史仍按事件当时 revision 展示。旧照片历史继续独立使用原接口。

## 错误及客户端动作

| HTTP | error_code 示例 | 动作 |
|---|---|---|
| 400 | INVALID_REQUEST、INVALID_CURSOR | 修正参数，不自动重试同一坏请求 |
| 401/403 | AUTH_REQUIRED、SESSION_EXPIRED、FORBIDDEN | 既有认证/权限恢复，保留草稿；不换盒子重放 |
| 404 | FILE_NOT_FOUND、SUBJECT_NOT_FOUND、MULTIBIRD_UNSUPPORTED | 资源消失/能力变化分别处理，均不表示无鸟 |
| 409 | VERSION_CONFLICT、REVISION_CHANGED、PROJECT_SNAPSHOT_CHANGED、IDEMPOTENCY_KEY_REUSED | 重新读权威状态并保留未提交意图；不静默覆盖或给原请求换体 |
| 410 | SUBJECT_REVISION_GONE、HISTORY_CURSOR_EXPIRED | 停止旧目标重放/重新打开历史窗口，保留可追溯信息 |
| 422 | INVALID_SUBJECT_DECISION、SUBJECT_READ_ONLY | 展示不可写或字段问题，不按网络故障重试 |
| 429/500/503 | RATE_LIMITED、INTERNAL_ERROR、MODEL_UNAVAILABLE、DEVICE_BUSY | 区分未发送、结果未知和已确认回执；必要时退避；已发送写保持原键原体 |

状态码/错误码对照表在 fixture manifest，OpenAPI 只声明适用于该操作的状态。坏参数/401/403/5xx 的写入失败不能产生部分人工结果或历史。

## 旧客户端兼容与待后端确认

后端明确 `legacy_photo_species_mode`：`primary_projection` 表示旧照片人工鸟种写入同事务投影到当前固定主鸟，新主鸟人工修改也更新旧人工视图；`read_only` 表示真实修改照片级鸟种时明确拒绝，不返回假成功。旧客户端保存标签时可能携带未变的人工鸟种，后端须区分等值保留与真正修改，不能因此阻断不相关的合法标签操作。旧多字段请求仍须全事务成功或失败，不做隐藏部分提交。无新快照时保留旧照片语义。

待确认八项：身份/revision、原图坐标/EXIF、评分与旧数据、事务和幂等作用域、旧人工投影、历史游标保留、上限/截断/阈值、能力和错误。样例提供的是可评审规则，真实源码/模型/数据库是否支持这些规则仍由后端回复；需要变更时更新草案、样例及指纹后重新评审。

## 校验与完成条件

```powershell
dart run tool/contracts/verify_multibird_contracts.dart --report docs/contracts/proposals/multibird-v1/mb1/mb1-validation.latest.json
flutter test test/contracts/multibird_contract_validation_test.dart test/contracts/contract_validation_test.dart test/bird_companion/acceptance/mb0_multibird_readiness_test.dart
dart run tool/contracts/verify_multibird_contracts.dart --require-joint
```

默认校验旧协议不可变、本地 MB0、引用、支持的 Schema 关键字、正反样例、状态转移及十状态覆盖。Schema 的条件、长度/数量、排他数值边界也被执行；跨字段约束由语义校验补齐。工具仅支持本协议使用的 JSON Schema 子集，不宣称完整实现 2020-12；出现未支持断言会拒绝本地校验，不能静默略过。

`--require-joint` 在缺少真实后端资料/签署时按预期返回 2。后端回复后复制填写 MB0 handoff 与 MB1 signoff，用 `--signoff <实际副本>` 检查绑定本次指纹和四类联系人。本地检查及“资料齐备”均不证明真实 API、幂等、数据库迁移或部署验收通过；这些在 MB2–MB9 留存实测证据。
