import 'package:aves/bird_companion/core/models/photo_models.dart' show SpeciesCandidate;
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_ui_tokens.dart';
import 'package:aves/bird_companion/features/tasks/presentation/widgets/task_v4b_components.dart';
import 'package:flutter/material.dart';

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
