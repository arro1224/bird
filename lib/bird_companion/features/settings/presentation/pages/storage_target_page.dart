import 'package:aves/bird_companion/core/widgets/navigation_guard.dart';
import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/core/data/app_data_change_bus.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/features/copy/domain/copy_models.dart';
import 'package:aves/bird_companion/features/settings/presentation/bird_settings_controller.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';

/// 存储设备页（迁移对照文档 §3.8）。
///
/// 实时列出盒子当前设备（后端交付前为协议字段 mock），支持设置用户别名；
/// 不再提供跨批次「设为默认目标」与预置设备卡片。
class StorageTargetPage extends StatefulWidget {
  const StorageTargetPage({super.key, required this.controller});

  final BirdSettingsController controller;

  @override
  State<StorageTargetPage> createState() => _StorageTargetPageState();
}

class _StorageTargetPageState extends State<StorageTargetPage> with WidgetsBindingObserver {
  List<StorageDeviceSummary>? _devices;

  /// 顶层推荐目标（§4.4 容错字段，审计 P1-3）；仅作展示预选，非默认盘。
  String? _recommendedTargetMediaId;
  Object? _error;
  bool _refreshing = false, _listening = false;
  StreamSubscription<AppDataChange>? _dataSubscription;
  StreamSubscription<void>? _sessionSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // maybeOf 走 dependOnInheritedWidget（listen），不能在 initState 同步段执行，
    // 推迟到首帧后（与 copy_job_list_page 同一写法）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_listening) return;
    final dependencies = BirdCompanionScope.maybeOf(context);
    if (dependencies == null) return;
    _listening = true;
    // v10 问题 5：设备拓扑/任务终态/会话恢复都触发自动刷新，不再靠手动检测。
    _dataSubscription = dependencies.dataChangeBus.changes.where((change) => change.affects(AppDataResource.device) || change.affects(AppDataResource.jobs)).listen((_) => _load());
    _sessionSubscription = dependencies.copyJobRecovery.sessionRefreshes.listen((_) => _load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_dataSubscription?.cancel());
    unawaited(_sessionSubscription?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final dependencies = BirdCompanionScope.maybeOf(context);
    if (dependencies == null) {
      // 独立预览/测试环境没有盒子会话，不访问仓库。
      if (mounted) setState(() => _devices = const []);
      return;
    }
    // 刷新失败保留上一次成功的设备列表：热插拔瞬间不能把仍在场的源卡一起清空。
    if (mounted) {
      setState(() {
        _refreshing = true;
        _error = null;
      });
    }
    try {
      final result = await dependencies.copyRepository.devices();
      if (mounted) {
        setState(() {
          _devices = result.devices;
          _recommendedTargetMediaId = result.recommendedTargetMediaId;
          _refreshing = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _refreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => BirdSettingsScaffold(
    title: '存储设备',
    body: ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.settingsPageHorizontal,
            AppSpacing.md,
            AppSpacing.settingsPageHorizontal,
            AppSpacing.xl,
          ),
          children: [
            if (_error != null) ...[
              _ErrorCard(error: _error!),
              const SizedBox(height: AppSpacing.md),
            ],
            if (_refreshing && _devices != null)
              const Padding(
                key: Key('storage-devices-refreshing'),
                padding: EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  children: [
                    SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 8),
                    Text('正在恢复设备…', style: TextStyle(color: SettingsTypography.secondary, fontSize: 17)),
                  ],
                ),
              ),
            if (_devices == null && _error == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_devices?.isEmpty ?? false)
              const BirdSettingsCard(
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Text(
                    '没有检测到外接存储设备，连接盒子后可查看实时设备列表。',
                    style: TextStyle(color: SettingsTypography.secondary),
                  ),
                ),
              )
            else
              for (final device in _devices ?? const <StorageDeviceSummary>[]) ...[
                _DeviceRow(
                  key: Key('storage-device-${device.mediaId}'),
                  device: device,
                  recommended: _recommendedTargetMediaId != null && device.mediaId == _recommendedTargetMediaId,
                  onRename: () => _renameDevice(device),
                  onSafeRemove: !_refreshing && _error == null && device.online && device.canBeTarget ? () => _safeRemoveDevice(device) : null,
                ),
                const SizedBox(height: AppSpacing.md),
              ],
          ],
        ),
      ),
    ),
  );

  /// RC3 安全移除（§4.5）：确认后请求盒子校验，安全则提示可拔出（保持期 60s）。
  Future<void> _safeRemoveDevice(StorageDeviceSummary device) async {
    final confirmed = await guardBirdNavigation(
      context,
      () => showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('移除「${device.presentationName}」？'),
          content: const Text(
            '请保持连接，等盒子提示可以拔出。相机卡和其他盘需分别确认。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('再想想'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('安全移除'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await BirdCompanionScope.of(context).copyJobRepository.safeRemoveDevice(
        device.mediaId,
        role: 'target',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.safeToRemove ? '仅「${device.presentationName}」可以拔出，请在 60 秒内拔出。' : '请先别拔出「${device.presentationName}」。${result.reason ?? "请等读写结束后重试。"}',
          ),
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = UserMessageMapper.fromError(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${message.title}：${message.message}')),
      );
    }
  }

  Future<void> _renameDevice(StorageDeviceSummary device) async {
    final controller = TextEditingController(text: device.userAlias ?? device.label);
    final alias = await guardBirdNavigation(
      context,
      () => showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('给设备命名'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 24,
            decoration: const InputDecoration(
              labelText: '用户别名',
              hintText: '例如：U 盘 Ee',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (alias == null || alias.isEmpty || !mounted) return;
    try {
      await BirdCompanionScope.of(context).copyRepository.setDeviceAlias(
        device.mediaId,
        alias,
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('设备别名已更新')),
      );
    } catch (error) {
      if (!mounted) return;
      final message = UserMessageMapper.fromError(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${message.title}：${message.message}')),
      );
    }
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    super.key,
    required this.device,
    required this.onRename,
    this.recommended = false,
    this.onSafeRemove,
  });

  final StorageDeviceSummary device;
  final VoidCallback onRename;

  /// 顶层推荐目标（§4.4）：仅提示上次成功目标，可修改的预选而非默认盘。
  final bool recommended;

  /// RC3 安全移除（§4.5）：仅在线且可作为目标的设备提供。
  final VoidCallback? onSafeRemove;

  @override
  Widget build(BuildContext context) {
    final capacityKnown = device.capacityBytes > 0 && device.freeBytes <= device.capacityBytes;
    final used = !capacityKnown ? 0.0 : ((device.capacityBytes - device.freeBytes) / device.capacityBytes).clamp(0.0, 1.0);
    final online = device.online;
    return BirdSettingsCard(
      borderColor: online ? null : AppColors.outline,
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              hint: '给设备命名',
              child: InkWell(
                onTap: onRename,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Row(
                    children: [
                      Icon(_kindIcon, size: 27, color: online ? AppColors.forestPrimary : AppColors.inkMuted),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(device.presentationName, style: SettingsTypography.item.copyWith(fontSize: 20)),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(Icons.edit_outlined, size: 20, color: SettingsTypography.secondary),
                    ],
                  ),
                ),
              ),
            ),
            if (!device.identityStable || recommended || !online || (!device.canBeSource && !device.canBeTarget))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (!device.identityStable) const _Badge('设备身份待确认', SettingsTypography.ink, AppColors.amberLight),
                    if (online && !device.canBeSource && !device.canBeTarget) const _Badge('用途待确认', SettingsTypography.ink, AppColors.amberLight),
                    if (recommended) const _Badge('上次复制到这里', SettingsTypography.heading, AppColors.forestSoft),
                    if (!online) const _Badge('已拔出', SettingsTypography.ink, AppColors.mist),
                  ],
                ),
              ),
            if (online) ...[
              const SizedBox(height: 6),
              Text(capacityKnown ? '可用 ${_formatBytes(device.freeBytes)}  /  共 ${_formatBytes(device.capacityBytes)}' : '暂时无法读取容量，请刷新。', style: SettingsTypography.body.copyWith(fontWeight: FontWeight.w500)),
              if (capacityKnown) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(value: used, minHeight: 7, borderRadius: BorderRadius.circular(8), color: AppColors.forestPrimary, backgroundColor: AppColors.forestSoft, semanticsLabel: '已用空间'),
              ],
            ],
            if (device.detail.isNotEmpty || device.filesystem.trim().isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('设备详情', style: SettingsTypography.item),
                expandedAlignment: Alignment.centerLeft,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      [
                        if (device.detail.isNotEmpty) device.detail,
                        if (device.filesystem.trim().isNotEmpty && !device.detail.toLowerCase().contains(device.filesystem.toLowerCase())) '格式 ${device.filesystem.toUpperCase()}',
                      ].join(' · '),
                      style: SettingsTypography.caption,
                    ),
                  ),
                ],
              ),
            if (onSafeRemove != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: Key('storage-safe-remove-${device.mediaId}'),
                  onPressed: onSafeRemove,
                  icon: const Icon(Icons.usb_outlined, size: 16),
                  label: const Text('安全移除'),
                ),
              ),
              const Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xffa45105)),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '看到「可以拔出」后再拔盘。',
                      style: TextStyle(fontSize: 17, height: 1.45, fontWeight: FontWeight.w600, color: Color(0xff894705)),
                    ),
                  ),
                ],
              ),
            ],
            if (!online) ...[
              const SizedBox(height: AppSpacing.xs),
              const Text(
                '当前无法复制到此设备。',
                style: TextStyle(color: Color(0xffa33628), fontSize: 17),
              ),
            ],
          ],
        ),
      ),
    );
  }

  IconData get _kindIcon => switch (device.kind) {
    'memory_card' || 'card_reader' => Icons.sd_card_outlined,
    'usb_flash' => Icons.usb_rounded,
    'external_hdd' || 'external_ssd' => Icons.speed_rounded,
    _ => Icons.storage_rounded,
  };
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.foreground, this.background);

  final String text;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(AppSpacing.radiusSmall),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: foreground,
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final message = UserMessageMapper.fromError(error);
    return BirdSettingsCard(
      borderColor: AppColors.danger,
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.danger),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              '${message.title}：${message.message}',
              style: const TextStyle(color: AppColors.danger, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  const gb = 1024 * 1024 * 1024;
  const tb = gb * 1024;
  if (bytes >= tb) return '${(bytes / tb).toStringAsFixed(1)} TB';
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(0)} MB';
}
