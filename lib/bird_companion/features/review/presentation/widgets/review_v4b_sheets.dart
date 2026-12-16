import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_photo_image.dart';
import 'package:aves/bird_companion/core/models/photo_models.dart' show PhotoSummary, SpeciesCandidate;
import 'package:aves/bird_companion/core/models/review_models.dart' show KeepState;
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// V4B 13 屏：弹层 · 改鸟种（发丝线列表，只标「当前 / 也很可能」，无概率数字）。
class SpeciesV4bPickResult {
  const SpeciesV4bPickResult({
    this.speciesId,
    required this.speciesName,
    this.openFullEditor = false,
  });

  final String? speciesId;
  final String speciesName;
  final bool openFullEditor;
}

Future<SpeciesV4bPickResult?> showSpeciesV4bPickerSheet(
  BuildContext context, {
  required String currentSpecies,
  String? currentSpeciesId,
  required List<SpeciesCandidate> candidates,
}) => showModalBottomSheet<SpeciesV4bPickResult>(
  context: context,
  isScrollControlled: true,
  backgroundColor: TaskUi.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _SpeciesV4bPickerBody(
    currentSpecies: currentSpecies,
    currentSpeciesId: currentSpeciesId,
    candidates: candidates,
  ),
);

class _SpeciesV4bPickerBody extends StatefulWidget {
  const _SpeciesV4bPickerBody({
    required this.currentSpecies,
    required this.currentSpeciesId,
    required this.candidates,
  });

  final String currentSpecies;
  final String? currentSpeciesId;
  final List<SpeciesCandidate> candidates;

  @override
  State<_SpeciesV4bPickerBody> createState() => _SpeciesV4bPickerBodyState();
}

class _SpeciesV4bPickerBodyState extends State<_SpeciesV4bPickerBody> {
  final _searchController = TextEditingController();
  late String _selectedName = widget.currentSpecies.trim();
  late String? _selectedId = widget.currentSpeciesId;

  static const _commonSpecies = ['白鹭', '中白鹭', '大白鹭', '苍鹭', '池鹭', '翠鸟', '林鹬', '大苇莺'];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<({String name, String? id, String tag})> _buildOptions() {
    final query = _searchController.text.trim();
    final seen = <String>{};
    final result = <({String name, String? id, String tag})>[];

    void addItem(String name, String? id, String tag) {
      final clean = name.trim();
      if (clean.isEmpty || !seen.add(clean)) return;
      if (query.isNotEmpty && !clean.contains(query)) return;
      result.add((name: clean, id: id, tag: tag));
    }

    if (widget.currentSpecies.trim().isNotEmpty) {
      addItem(widget.currentSpecies, widget.currentSpeciesId, '当前');
    }
    for (var i = 0; i < widget.candidates.length; i++) {
      final c = widget.candidates[i];
      final isCurrent = c.name.trim() == widget.currentSpecies.trim();
      addItem(c.name, c.speciesId, isCurrent ? '当前' : (i <= 1 ? '也很可能' : ''));
    }
    for (final name in _commonSpecies) {
      addItem(name, null, '');
    }
    if (query.isNotEmpty && !seen.contains(query)) {
      result.insert(0, (name: query, id: null, tag: '自定义'));
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final options = _buildOptions();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + bottomInset),
        child: Column(
          key: const Key('review-v4b-species-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '改这张的鸟种',
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: TaskUi.ink),
                  ),
                ),
                TextButton(
                  key: const Key('review-v4b-open-full-editor'),
                  onPressed: () => Navigator.of(context).pop(
                    SpeciesV4bPickResult(
                      speciesId: _selectedId,
                      speciesName: _selectedName,
                      openFullEditor: true,
                    ),
                  ),
                  child: const Text('更多编辑', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              '修改后覆盖原建议，相机卡原片不动',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500, color: TaskUi.ink2),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('review-v4b-species-search'),
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: TaskUi.ink),
              decoration: InputDecoration(
                hintText: '输入鸟名搜索',
                hintStyle: const TextStyle(fontSize: 16.5, color: TaskUi.muted),
                prefixIcon: const Icon(Icons.search_rounded, color: TaskUi.muted),
                filled: true,
                fillColor: TaskUi.paper,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: TaskUi.hair),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: TaskUi.hair),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: options.length,
                separatorBuilder: (_, _) => const Divider(height: 1, thickness: 1, color: TaskUi.hair),
                itemBuilder: (_, index) {
                  final item = options[index];
                  final selected = item.name == _selectedName;
                  return InkWell(
                    key: Key('review-v4b-species-option-${item.name}'),
                    onTap: () => setState(() {
                      _selectedName = item.name;
                      _selectedId = item.id;
                    }),
                    child: Container(
                      color: selected ? TaskUi.forestSoft : null,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: selected ? TaskUi.forest : TaskUi.ink,
                              ),
                            ),
                          ),
                          if (item.tag.isNotEmpty)
                            Text(
                              item.tag,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: selected ? TaskUi.forest : TaskUi.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            TaskV4bPrimaryButton(
              key: const Key('review-v4b-species-confirm'),
              label: '改用这个',
              onPressed: _selectedName.trim().isEmpty
                  ? null
                  : () => Navigator.of(context).pop(
                      SpeciesV4bPickResult(
                        speciesId: _selectedId,
                        speciesName: _selectedName.trim(),
                      ),
                    ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: TaskUi.muted,
                minimumSize: const Size(double.infinity, 48),
                textStyle: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }
}

/// V4B 12 屏：挑片 · 熟手快挑（暗室顶栏 + 宣纸双列卡片网格 + 一键留已选 N 张）。
class FastPickV4bPage extends StatefulWidget {
  const FastPickV4bPage({
    super.key,
    required this.photoIds,
    required this.initialKeepMap,
    required this.onApplyDecisions,
    this.onJumpToPhoto,
    this.photos = const [],
    this.media,
  });

  final List<String> photoIds;
  final Map<String, KeepState> initialKeepMap;
  final Future<void> Function(Map<String, KeepState> updates) onApplyDecisions;
  final ValueChanged<String>? onJumpToPhoto;
  final List<PhotoSummary> photos;
  final ReviewMediaContext? media;

  @override
  State<FastPickV4bPage> createState() => _FastPickV4bPageState();
}

class _FastPickV4bPageState extends State<FastPickV4bPage> {
  late final Set<String> _keptIds = {
    for (final id in widget.photoIds)
      if (widget.initialKeepMap[id] == KeepState.keep || widget.initialKeepMap[id] == KeepState.featured) id,
  };
  late final Map<String, PhotoSummary> _photosById = {
    for (final photo in widget.photos) photo.id: photo,
  };
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final total = widget.photoIds.length;
    final keptCount = _keptIds.length;
    final dropCount = total - keptCount;
    final media = widget.media;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        key: const Key('review-v4b-fast-pick-page'),
        backgroundColor: TaskUi.darkBg,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: TaskUi.darkBg,
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                child: SizedBox(
                  height: 52,
                  child: Row(
                    children: [
                      TextButton.icon(
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.chevron_left_rounded, size: 26),
                        label: const Text('返回'),
                        style: TextButton.styleFrom(
                          foregroundColor: TaskUi.darkInk,
                          minimumSize: const Size(0, TaskUi.minTouch),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '快挑 · 共 $total 张',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: TaskUi.darkInk),
                        ),
                      ),
                      TextButton(
                        key: const Key('review-v4b-switch-single'),
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF7EE0A3),
                          minimumSize: const Size(0, TaskUi.minTouch),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          textStyle: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w500),
                        ),
                        child: const Text('切到逐张'),
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: TaskUi.gutter, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFF151917),
                  border: Border(
                    top: BorderSide(color: TaskUi.darkSep),
                    bottom: BorderSide(color: TaskUi.darkSep),
                  ),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '点图切换留/不用 · 长按看大图',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16.5, color: TaskUi.darkInk2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '已留 $keptCount 张',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF7EE0A3),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(TaskUi.gutter),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.9,
                  ),
                  itemCount: widget.photoIds.length,
                  itemBuilder: (_, index) {
                    final id = widget.photoIds[index];
                    final kept = _keptIds.contains(id);
                    final photo = _photosById[id];
                    final species = photo?.displaySpecies?.trim();
                    final caption = (species != null && species.isNotEmpty && species != '未知鸟种')
                        ? '第 ${index + 1} 张 · $species'
                        : '第 ${index + 1} 张';
                    return InkWell(
                      key: Key('review-v4b-fast-card-$id'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: _saving
                          ? null
                          : () => setState(() {
                              if (kept) {
                                _keptIds.remove(id);
                              } else {
                                _keptIds.add(id);
                              }
                            }),
                      onLongPress: widget.onJumpToPhoto == null
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              widget.onJumpToPhoto!(id);
                            },
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF171B19),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: kept ? const Color(0xFF7EE0A3) : const Color(0x26FFFFFF),
                            width: kept ? 2.2 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (photo != null && media != null)
                                    ProgressivePhotoImage(
                                      photo: photo,
                                      kind: MediaAssetKind.thumbnail,
                                      loader: media.loader,
                                      coordinator: media.coordinator,
                                      deviceNamespace: media.deviceNamespace,
                                      allowNetworkFallback: media.allowNetworkFallback,
                                      fit: BoxFit.cover,
                                      legacyCacheVariant: 'fast-pick-v5-thumb',
                                      placeholderBuilder: (_) => const ColoredBox(color: Color(0xFF1E2320)),
                                      failureBuilder: (_, _, _) => Center(
                                        child: Text(
                                          '#${index + 1}',
                                          style: const TextStyle(
                                            fontSize: 26,
                                            fontWeight: FontWeight.w700,
                                            color: TaskUi.darkInk2,
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    ColoredBox(
                                      color: const Color(0xFF1C201E),
                                      child: Center(
                                        child: Text(
                                          '#${index + 1}',
                                          style: const TextStyle(
                                            fontSize: 26,
                                            fontWeight: FontWeight.w700,
                                            color: TaskUi.darkInk2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    top: 8,
                                    right: 8,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: kept ? TaskUi.brand : const Color(0xBF0D0F0E),
                                        borderRadius: BorderRadius.circular(99),
                                        border: kept ? null : Border.all(color: const Color(0x40FFFFFF)),
                                      ),
                                      child: Text(
                                        kept ? '✓ 留下' : '不留',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              child: Text(
                                caption,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w500,
                                  color: TaskUi.darkInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(TaskUi.gutter, 10, TaskUi.gutter, 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF151917),
                    border: Border(top: BorderSide(color: TaskUi.darkSep)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '未选的 $dropCount 张不留，原片不动',
                        style: const TextStyle(fontSize: 16.5, color: TaskUi.darkInk2),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 54,
                              child: OutlinedButton(
                                key: const Key('review-v4b-fast-select-all'),
                                onPressed: _saving
                                    ? null
                                    : () => setState(() {
                                        if (keptCount == total) {
                                          _keptIds.clear();
                                        } else {
                                          _keptIds.addAll(widget.photoIds);
                                        }
                                      }),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: TaskUi.darkInk,
                                  side: const BorderSide(color: Color(0x38FFFFFF)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  textStyle: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w500),
                                ),
                                child: Text(keptCount == total ? '全都不留' : '全选本页'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 54,
                              child: FilledButton(
                                key: const Key('review-v4b-fast-apply'),
                                onPressed: _saving
                                    ? null
                                    : () async {
                                        setState(() => _saving = true);
                                        try {
                                          final updates = <String, KeepState>{
                                            for (final id in widget.photoIds)
                                              id: _keptIds.contains(id) ? KeepState.keep : KeepState.discard,
                                          };
                                          await widget.onApplyDecisions(updates);
                                          if (context.mounted) Navigator.of(context).pop();
                                        } finally {
                                          if (mounted) setState(() => _saving = false);
                                        }
                                      },
                                style: FilledButton.styleFrom(
                                  backgroundColor: TaskUi.brand,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  textStyle: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.w600),
                                ),
                                child: Text(_saving ? '正在保存…' : '留已选 $keptCount 张'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
