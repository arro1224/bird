# 相册“多鸟”分类：补充 1 协议

线协议 `multibird-gallery-v1`；App 配置 `multibird-gallery-v1@app-20261210.1`；判定规则 `completed-detection-min2-v1`。本批只增加可校验的规则、接口契约及交付说明，不接通生产 HTTP、不实现首页按钮。原 `birdbox-v1@1.0.0`、MB0/MB1 证据和 `multibird-v1@app-20261209.1` 保持原状。

## 1. 分类判定

“多鸟”是自动分类，不能由手动标签、不同鸟种数、Top-K 候选数或旧 `num_birds` 猜测。它表示同一照片的已完成检测结果至少有两个鸟目标，包括后续按体积/清晰度过滤的目标。同种两只也算。分类失败、鸟种待确认不改变已完成检测的目标数量。

唯一依据是既有 N3 的版本匹配摘要：

| N3 状态 | 分类 |
| --- | --- |
| `availability=ready`，`candidate_count>=2` | 多鸟 |
| `ready`，`truncated=true`，导出的目标至少 1 个 | 多鸟；截断证明还有被省略目标，即使总数未知 |
| `ready`，`candidate_count=1`，未截断 | 单鸟 |
| `ready`，`candidate_count=0`，未截断 | 已确认无鸟 |
| `pending/processing/failed/legacy/not_found` | 未知；不得填零或归单鸟 |

继续遵守 MB1 摘要约束：未就绪时所有多鸟结果字段为 null；截断时已知总数必须大于导出数量，未知可为 null；未截断总数必须等于数量。非法摘要不能参与分类。项目列表中的有效照片不能以 `not_found` 结果充数，应刷新该项目版本。

重识别将增加项目版本、照片版本和识别 revision，并重新计算成员关系及数量。原多鸟变成处理中时从多鸟分类移出，记入未知；完成后可回到多鸟或成为单鸟。N2 修改鸟种/过滤理由不改变检测数量及主鸟身份；非主鸟修改不得覆盖照片主鸟投影。revision 变化后不按鸟的显示编号迁移旧草稿。

## 2. 能力协商

沿用 R0 `GET /api/v1/recognition-capabilities`，新增独立的 `data.multibird_gallery`。下面仅为新增对象片段，不是完整 R0 响应：

```json
{
  "contract_version": "multibird-gallery-v1",
  "classification_rule": "completed-detection-min2-v1",
  "list_filter": true,
  "project_counts": true,
  "snapshot_pagination": true,
  "maximum_page_size": 60
}
```

该已识别版本对象字段严格；缺失/null/未来版本独立忽略，不能往原严格 `data.multibird` 内塞字段。任一子能力启用，必须同时声明既有 `data.multibird.contract_version=multibird-v1` 和 `summaries=true`。N1–N4 原语义不变。

`list_filter` 表示本协议完整筛选组合可用于服务端列表；`project_counts` 表示项目统计和当前筛选统计均可完整提供。允许仅统计能力，或仅筛选能力。统计能力关闭时两个统计字段都返回 null。已声明支持但索引尚未就绪，应返回 503 `GALLERY_INDEX_NOT_READY`，不可成功返回半个项目的数量。

## 3. 列表查询

沿用 `GET /api/v1/projects/{projectId}/files`，保留 Bearer 认证与 `X-Api-Version: v1`。本扩展额外要求 `X-BirdBox-Multibird-Gallery: multibird-gallery-v1`；无此头的原请求完全沿用旧列表响应与语义。GET 没有 JSON body，fixture 的 `ListRequest` 只是路径/头/参数的测试表示。

示例：`GET /api/v1/projects/p1/files?bird_count_min=2&page_size=60&sort=captured_at_desc`，携带上述请求头。`projectId`、游标、查询值需要正确 URL 编码。

| 参数 | 约束及语义 |
| --- | --- |
| `bird_count_min` | 可省略；启用多鸟时只能为整数 2 |
| `page_size` | 1–60，默认 60 |
| `sort` | 默认 `captured_at_desc`；详见下文 |
| `cursor` | 后端不透明游标；存在时必须带 `expected_project_version` |
| `expected_project_version` | 安全非负整数；首请求可省略，此后绑定首响应版本 |
| `species/search` | 可省略、非空，最长 512 字符；沿用照片主鸟投影及现有别名处理 |
| `min_score/min_confidence` | 前者非负，沿用项目原评分量纲，不限定为 5 分；后者 0–1 |
| `tags` | 1–100 个非空标签，每个最长 256 字符；`tags=a&tags=b`，AND |
| `keep_state` | `pending/keep/discard/featured`；本扩展的 keep 包含 featured，与 App 显示保持一致 |
| `analysis_state` | `queued/processing/completed/low_confidence/skipped/failed` |
| `clarity_state` | `clear/average/blurred` |
| `recognition_state` | `recognized/needs_review/unknown`，沿用照片主鸟确认口径 |
| `recommended_only` | boolean，默认 false |
| `group_id/scene_id` | 现有不透明分组/场景标识 |

以上条件全部 AND，不能因为加入多鸟丢掉待确认、保留、场景或搜索条件。用户未填的条件在 `applied_filter` 中回显 null，标签回显空数组，`recommended_only` 回显 false。search/species/标签 trim 后转小写，标签去重并按 Unicode 码点排序；不透明 ID 不改写。规范化结果绑定游标。

鸟种筛选沿用照片级 `user_species` 和原主鸟识别候选（含中英/学名/ID及现有别名）的匹配规则，搜索还包含文件名和照片标签。非主鸟鸟种不自动加入照片级候选，不宣称已支持“任意鸟命中”。最小置信度使用照片主鸟第一候选；缺少有效分数/置信度不满足相应最小值。已确认类别使用原 high + top1_class 规则，待确认使用原 medium/unknown 或旧 low_confidence/空候选规则；不可用检测目标数替代确认状态。别名继续使用项目既有映射，不新增自创鸟种库；fixture 采用规范鸟种值。

支持排序：`captured_at_desc/asc`、`score_desc/asc`、`confidence_desc/asc`、`recommended_desc`、`filename_asc/desc`。推荐排序先推荐项，再评分降序；文件名忽略大小写；每种排序的相等项最终按 `file_id` 的 Unicode 码点升序稳定排列。缺失分数/置信度按 -1，缺失时间按 Unix 0，时间按瞬时值比较。此规则仅约束本扩展，不改变旧调用的排序。

启用统计但未启用 list_filter 时，允许旧有分页/排序、keep/analysis/group/scene 条件；不得发送新高级筛选或 `bird_count_min`。App 可在此模式下走 N3 全量扫描。

## 4. 返回、计数与分页

200 响应严格为 `data.items/version/has_more/next_cursor/multibird_gallery`，完整形状以 [Schema](multibird-gallery-v1.schema.json) 为准。原照片 DTO 继续由原协议负责，保留原附加照片字段；扩展要求每条照片有稳定 file_id 和安全整数 version，不另造逐鸟列表代替照片。每卡摘要仍走 N3，同设备/项目/照片版本匹配后才显示。

`data.multibird_gallery` 包含 contract/rule、device_id、project_id、project_version、完整 applied_filter、sort、page_size 和两个统计字段：

- `project_counts`：scope 固定 `project_snapshot`；包含 project_photo_count、no_bird_photo_count、single_bird_photo_count、multibird_photo_count、unknown_photo_count。四类互斥且和等于项目照片总数，不受当前筛选影响。
- `matched_photo_count`：本次全部 AND 条件匹配的照片总数，与当前已加载条目数分开。两项均可为 null，且在统计子能力关闭时必须同时为 null。

一张多鸟照片记为 1 张；不得把检测鸟数放进照片统计。unknown 可大于零，同时多鸟统计为零：这是当前识别结果中的零，需提示仍有未知照片，不宣称项目中现实没有多鸟。无法确认项目范围或版本时不展示全项目计数。

项目版本来自列表 `data.version`，不取照片版本最大值。首响应固定 device/project/project_version，后续游标绑定这三者、完整规范化筛选、排序及 page_size。页间不得重复、漏项或重排；has_more=true 时必须非空并提供新游标，最终页 next_cursor=null。

项目中新增、删除、重识别或任何影响列表/统计的提交均需推进项目版本；陈旧版本返回 409，不拼接两个版本结果。筛选/排序/page_size 改变后旧游标不得复用。补充 2 应取消旧请求、清空旧页和统计、保留用户选择的分类与筛选后从第一页重查，使用查询代次隔离迟到响应，防止设备/项目切换后串数据。

## 5. 旧盒子、离线与失败

优先使用已验证 R0 的新服务端能力；R0 未获取成功时处于不可用/加载态，不能凭缓存猜测在线能力。未知新扩展版本与原 N3 独立协商。

| 能力或状态 | 计划行为 |
| --- | --- |
| 新 list_filter + N3 | 服务端全项目筛选；counts 缺失则不显示全项目数字 |
| 只有既有 N3 | 原文件列表逐页扫描整个项目，N3 每次最多 60 张，固定项目版本；显示进度 |
| N3 扫描尚未完成 | 可展示已确认命中的照片，标明“正在查找”；不能把已发现数量当总数，也不能确认空结果 |
| N3 扫描完成且版本一致 | 才能得出完整集合、统计和空结果；再按同一规则排序 |
| 离线或暂时故障且有已验证缓存 | 仅展示相同设备/项目/照片版本的缓存范围，写明“已缓存范围”，不宣称当前项目总数 |
| 原盒子无 N3 / 明确 404 不支持 | 入口仍可见并解释支持要求，不能展示成功的零张 |
| 401/403 | 先恢复认证；不作为普通离线错误继续请求受限数据 |

N3 失败不能转成零目标；扫描期间任何项目版本变化整轮失效。N3 只读，不写逐鸟日志、pending operation 或项目写锁。无确认完成的全量覆盖时禁止“复制全部多鸟结果”，但可以对已核对的显式选择集走原复制预检。

错误：400 INVALID_REQUEST / INVALID_CURSOR / CURSOR_QUERY_MISMATCH / CONTRACT_HEADER_REQUIRED；401 AUTH_REQUIRED / SESSION_EXPIRED；403 FORBIDDEN；404 PROJECT_NOT_FOUND / MULTIBIRD_GALLERY_UNSUPPORTED；409 PROJECT_SNAPSHOT_CHANGED（details.current_project_version 必须提供）；410 GALLERY_CURSOR_EXPIRED；422 GALLERY_FILTER_UNSUPPORTED；429 RATE_LIMITED；500 INTERNAL_ERROR；503 GALLERY_INDEX_NOT_READY / DEVICE_BUSY。错误体沿用 error_code/error_message，可带 details。不得把错误包装为 200 的空列表。410 清游标重查；429/503 尊重重试信息并显示暂不可用；422 采用完整 N3 扫描或明确不支持，不允许静默删条件。

## 6. 复制边界

原 `gallery-filter-v1` 严格对象没有多鸟条件。不能静默追加 `bird_count_min`，也不能删掉它后把剩余条件发送成“全部筛选复制”。本补充选择原 `selected_assets` 复制路径，生成不可变唯一资产集合：

1. “全部筛选结果”先在一个项目版本完成全量枚举；显式勾选允许使用已核对的子集，并在确认页写明范围。
2. 使用原 manifest 核对 file_id→asset_id、照片版本及 manifest_revision。资产映射以 manifest 为准，照片旧 asset 字段不能覆盖它。
3. 封存设备/项目/版本、完整筛选与源照片 ID/版本，去重 asset_id，再走原预检、确认和提交。RAW/JPEG 共享资产时，源照片条数与唯一资产数允许不同；任何鸟的 subject_id 不能充作 asset_id。
4. 枚举中途重识别或版本变化则取消重建；封存后是确认时的固定选择快照，后续新照片不自动加入。持续复制单独沿用既定规则，不能把一次性快照冒充动态多鸟订阅。

Schema 中 `CopySelectionProof`、`CountPresentation`、`Dataset`、`MembershipCase`、`Transition` 都是本地测试/证明格式，不是新增后端请求体。不得把其中的 context、source_photos 或证明字段塞进旧复制 API。fixture 的 asset 映射是合成 manifest 参照，并非真实盒子导出记录。

## 7. 补充 2 的落地约束

首页顺序为“全部、多鸟、识别度高、待确认、已跳过……”；多鸟入口首屏可见，筛选按钮固定，其他类别保留。选择多鸟后保持多鸟主分类，筛选面板可叠加待确认/保留/鸟种等条件，并能看清有效条件；清除附加条件不应意外退出多鸟。多鸟缩略图继续使用 MB6 摘要，选择和复制单位始终是照片/资产。

文案区分加载、扫描进度、已缓存范围、明确不支持、暂时失败、真实空结果和未知识别数据。未完成扫描不显示“多鸟 0”；已完整枚举但还有未知项时，提示“当前已识别结果中暂无多鸟，另有 N 张待完成识别”。不要以真实多鸟照片尚未入库误报 UI 故障。

新增分类/筛选恢复使用独立版本化存储或明确升级，不把新条件塞进旧严格查询序列化对象。设备+项目隔离，只保存可重建的规范化条件、排序和滚动锚点；不跨启动复用服务器游标。遇到旧缓存缺版本/识别 revision，保持未知并刷新，不伪造迁移结果。

## 8. 本地校验与实际验收

[fixtures](../../../../../test/contracts/multibird-gallery-v1/fixtures.json) 明确标为合成契约输入，覆盖正反例、翻页/统计、旧能力、离线、复制和重识别变化。校验工具同时验证原 v1、MB0 和 MB1 指纹，默认不要求后端联合签署空模板被补填。

```powershell
dart run tool/contracts/verify_multibird_gallery_contracts.dart --check-runtime-baseline --report build/mgc1-validation.json
```

这只能证明本地契约一致、补充 1 未改 App；不能证明盒子已部署、索引实现正确或 UI 已上线。补充 2 实现首页全链路；补充 3 先用标明合成来源的演示数据验证，再用真实盒子复核分页、未知结果、重识别、离线和复制资产集合。MB9 原实机/发布证据仍需交付。
