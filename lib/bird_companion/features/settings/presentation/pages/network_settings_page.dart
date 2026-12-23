import 'dart:async';

import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/core/models/device_models.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';
import 'package:aves/bird_companion/features/connection/domain/connection_cancellation.dart';
import 'package:aves/bird_companion/features/connection/domain/provisioning_models.dart';
import 'package:aves/bird_companion/features/connection/domain/provisioning_error.dart';
import 'package:aves/bird_companion/features/connection/domain/provisioning_repository.dart';
import 'package:aves/bird_companion/features/connection/presentation/direct_ap_handoff_cubit.dart';
import 'package:aves/bird_companion/features/connection/presentation/network_provisioning_cubit.dart';
import 'package:aves/bird_companion/features/connection/presentation/pages/direct_ap_handoff_panel.dart';
import 'package:aves/bird_companion/features/connection/presentation/pages/network_provisioning_page.dart';
import 'package:aves/bird_companion/features/connection/presentation/widgets/k7_device_artwork.dart';
import 'package:aves/bird_companion/features/connection/data/platform/phone_wifi_platform.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_scaffold.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_card.dart';
import 'package:aves/bird_companion/features/settings/presentation/widgets/bird_settings_row.dart';
import 'package:dio/dio.dart';
import 'package:aves/bird_companion/features/settings/presentation/settings_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class NetworkSettingsPage extends StatefulWidget {
  const NetworkSettingsPage({super.key, required this.repository, this.onProvisioningCompleted, this.phoneWifi, this.demoMode = false, this.deviceId, this.recoverBleOnOpen = false});
  final ProvisioningRepository repository;
  final ProvisioningCompletionHandler? onProvisioningCompleted;
  final PhoneWifiPlatform? phoneWifi;
  final bool demoMode;
  final String? deviceId;
  final bool recoverBleOnOpen;
  @override
  State<NetworkSettingsPage> createState() => _NetworkSettingsPageState();
}

class _NetworkSettingsPageState extends State<NetworkSettingsPage> with WidgetsBindingObserver {
  late final NetworkProvisioningCubit _cubit;
  BirdCompanionDependencies? _dependencies;
  DirectApHandoffCubit? _handoff;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  ProvisioningDeviceInfo? _deviceInfo;
  String? _deviceId, _controlError;
  CancelToken? _controlToken;
  int _controlGeneration = 0;
  bool _initialized = false, _bleDisconnected = true, _recovering = false, _confirmingStop = false;
  bool _wasDirect = false, _stopRequested = false, _phoneRecovered = false, _deviceChanged = false, _openingWifiProvisioning = false;
  String? _lastDisabledReason;

  bool get _demoMode => widget.demoMode || _dependencies?.isEmbeddedDemo == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final dependencies = _dependencies = BirdCompanionScope.maybeOf(context);
    _handoff = _demoMode ? null : dependencies?.createDirectApHandoff();
    _cubit = NetworkProvisioningCubit(
      widget.repository,
      directApHandoff: _handoff,
      reconcileStop: true,
      resolveStaEndpoint: dependencies?.resolveStaEndpoint,
      diagnostic: dependencies?.connectionAttempts.record,
      onIntentStarted: dependencies == null
          ? null
          : (id) {
              final session = dependencies.deviceSessionCubit;
              session.beginNetworkIntent(id);
              if ((_stopRequested || _cubit.state.phase == NetworkProvisioningPhase.stoppingDirectAp) && session.state.device?.id == _deviceId && session.state.isConnected && session.state.device?.networkMode == NetworkMode.directAp) {
                session.disconnected('正在退出盒子直连，旧网络业务连接尚未验证。');
              }
            },
      onIntentEnded: dependencies?.deviceSessionCubit.endNetworkIntent,
    );
    final repository = widget.repository;
    final sessionRepository = repository is ProvisioningSessionRepository ? repository as ProvisioningSessionRepository : null;
    _deviceInfo = sessionRepository?.connectedDeviceInfo;
    _deviceId = widget.deviceId ?? dependencies?.deviceSessionCubit.state.device?.id ?? _deviceInfo?.deviceId;
    _deviceChanged = widget.deviceId != null && dependencies != null && dependencies.deviceSessionCubit.state.device?.id != widget.deviceId;
    if (_deviceInfo?.deviceId != _deviceId) _deviceInfo = null;
    _bleDisconnected = _deviceInfo == null;
    _wasDirect = dependencies?.deviceSessionCubit.state.device?.networkMode == NetworkMode.directAp;
    _subscriptions.add(
      _cubit.stream.listen((state) {
        if (!mounted) return;
        if (state.confirmedMode == ProvisioningNetworkMode.directAp || state.recoveredMode == ProvisioningNetworkMode.directAp) {
          _wasDirect = true;
        }
        setState(() {});
      }),
    );
    final handoff = _handoff;
    if (handoff != null) {
      _subscriptions.add(
        handoff.stream.listen((state) {
          if (!mounted || _deviceChanged) return;
          if (state.phase == DirectApHandoffPhase.directApConnected &&
              state.pending?.deviceId == _deviceId &&
              dependencies?.deviceSessionCubit.state.isConnected == true &&
              dependencies?.deviceSessionCubit.activeAttemptId == state.pending?.attemptId) {
            _phoneRecovered = state.pending!.isSta;
            _cubit.acceptVerifiedHandoff(state.pending!.completion, state.pending!.operationId);
          }
          setState(() {}); // Keep the original settings route after recovery.
        }),
      );
    }
    if (sessionRepository != null) {
      _subscriptions.add(
        sessionRepository.disconnects.listen((_) {
          if (mounted) {
            _cubit.cancelNetworkStatusRead();
            setState(() => _bleDisconnected = true);
          }
        }),
      );
    }
    if (dependencies != null) {
      _subscriptions.add(dependencies.connectivityMonitor.onTransportChanged.listen((_) => _handoff?.networkChanged()));
      _subscriptions.add(
        dependencies.deviceSessionCubit.stream.listen((state) {
          if (!mounted) return;
          if (_deviceId != null && state.device?.id != _deviceId) {
            _deviceChanged = true;
            _cancelControl();
            _cubit.backToMethodSelection();
          }
          setState(() {});
        }),
      );
    }
    final info = _deviceInfo;
    if (info != null) {
      unawaited(_cubit.resumeAfterBleReconnect(info, handoffDirectAp: false, verifyBusiness: false, entryPoint: 'settings_open'));
    } else if (widget.recoverBleOnOpen && !_deviceChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_recoverControl());
      });
    }
  }

  @override
  void dispose() {
    ++_controlGeneration;
    _controlToken?.cancel('Settings page disposed');
    WidgetsBinding.instance.removeObserver(this);
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_handoff?.close());
    unawaited(_cubit.close());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _handoff?.lifecycleChanged(resumed: state == AppLifecycleState.resumed);

  Future<void> _recoverControl() async {
    if (_recovering || _deviceChanged || _deviceId == null) return;
    final repository = widget.repository;
    final id = _deviceId!;
    final generation = ++_controlGeneration;
    final token = _controlToken = CancelToken();
    final deadline = Timer(const Duration(seconds: 30), () {
      if (mounted && generation == _controlGeneration) {
        _cancelControl(timedOut: true);
      }
    });
    setState(() {
      _recovering = true;
      _controlError = null;
    });
    try {
      if (repository is! BleControlRecovery) throw const DirectApConfigurationUnavailable();
      final info = await (repository as BleControlRecovery).recoverBleControl(id, token);
      token.throwIfCancellationRequested();
      if (!mounted || generation != _controlGeneration || _deviceChanged || info.deviceId != id) return;
      _deviceInfo = info;
      _bleDisconnected = false;
      await _cubit.resumeAfterBleReconnect(info, handoffDirectAp: false, verifyBusiness: false, cancelToken: token, entryPoint: 'settings_ble_recovered');
      if (!mounted || generation != _controlGeneration || _deviceChanged) return;
      if (_cubit.state.error != null && !_statusUnconfirmed) _controlError = '暂时无法读取网络，请刷新重试。';
    } catch (error) {
      if (mounted && generation == _controlGeneration && !token.isCancelled) {
        final message = UserMessageMapper.fromError(error);
        _controlError = '蓝牙控制恢复未完成：${message.title}。${message.message}';
      }
    } finally {
      deadline.cancel();
      if (mounted && generation == _controlGeneration) {
        setState(() {
          _recovering = false;
          _controlToken = null;
        });
      }
    }
  }

  void _cancelControl({bool timedOut = false}) {
    ++_controlGeneration;
    _controlToken?.cancel(timedOut ? const BleControlRecoveryException(BleControlRecoveryFailure.timeout) : 'User cancelled control recovery');
    _controlToken = null;
    if (mounted) {
      setState(() {
        _recovering = false;
        _controlError = timedOut ? '蓝牙恢复超时，当前网络连接保持原状，请重试。' : '已取消连接，当前网络连接保持原状。';
      });
    }
  }

  Future<void> _stopDirectAp() async {
    if (_confirmingStop || _bleDisconnected || _recovering || _deviceChanged || _openingWifiProvisioning || _cubit.networkOperationBusy) return;
    setState(() => _confirmingStop = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('断开盒子直连？'),
          content: const Text('盒子会尝试连回之前的 Wi-Fi，手机会重新检查连接。'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('断开并恢复 Wi-Fi')),
          ],
        ),
      );
      if (!mounted || confirmed != true || _deviceChanged || _bleDisconnected || _recovering || _cubit.networkOperationBusy) return;
      setState(() {
        _stopRequested = true;
        _phoneRecovered = false;
      });
      await _cubit.stopDirectAp(confirmCurrentState: true, canProceed: () => mounted && !_deviceChanged && !_bleDisconnected && !_recovering);
    } finally {
      if (mounted) setState(() => _confirmingStop = false);
    }
  }

  Widget _primaryAction(String label, VoidCallback? onPressed) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.forestPrimary,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 58),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: SettingsTypography.item.copyWith(fontWeight: FontWeight.w600),
      ),
      child: Text(label, textAlign: TextAlign.center),
    ),
  );

  Widget _controlControls() {
    final canRefresh = !_recovering && !_confirmingStop && !_openingWifiProvisioning && !_cubit.networkOperationBusy && !_deviceChanged && _deviceId != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(_bleDisconnected ? Icons.bluetooth_disabled_rounded : Icons.bluetooth_connected_rounded, color: SettingsTypography.secondary, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _recovering
                    ? '正在连接蓝牙…'
                    : _bleDisconnected
                    ? '蓝牙已断开'
                    : '蓝牙已连接',
                style: SettingsTypography.body,
              ),
            ),
            if (_recovering)
              TextButton(onPressed: _cancelControl, child: const Text('取消连接'))
            else if (!_bleDisconnected)
              Tooltip(
                message: '刷新蓝牙状态',
                child: TextButton.icon(
                  onPressed: canRefresh ? _recoverControl : null,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  label: const Text('刷新'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 6)),
                ),
              ),
          ],
        ),
        if (_controlError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_controlError!)),
        if (_bleDisconnected && !_recovering) ...[
          const SizedBox(height: 16),
          const Text('设置 Wi-Fi 需要连接盒子的蓝牙。', key: ValueKey('wifi-needs-ble'), style: SettingsTypography.body),
          const SizedBox(height: 12),
          _primaryAction('重新连接蓝牙', canRefresh ? _recoverControl : null),
        ],
      ],
    );
  }

  Widget _connectionCard({required String name, required String network, required String connection, required bool online}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const ExcludeSemantics(child: K7DeviceArtwork(size: 82)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: SettingsTypography.title),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Icon(online ? Icons.check_circle_rounded : Icons.link_off_rounded, size: 20, color: online ? AppColors.forestPrimary : SettingsTypography.secondary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(connection, style: SettingsTypography.body.copyWith(color: online ? AppColors.forestPrimary : SettingsTypography.secondary)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            const Icon(Icons.wifi_rounded, size: 22, color: SettingsTypography.secondary),
            const SizedBox(width: 10),
            const Text('当前网络', style: SettingsTypography.body),
            const SizedBox(width: 12),
            Expanded(
              child: Text(network, textAlign: TextAlign.end, style: SettingsTypography.item),
            ),
          ],
        ),
      ),
      _controlControls(),
    ],
  );

  Widget _wifiActions({required bool switching}) {
    final manual = _deviceInfo?.capabilities.wifiManual == true;
    final scan = _deviceInfo?.capabilities.wifiScan == true;
    if (!manual && !scan) return const SizedBox.shrink();
    VoidCallback? open(WifiSettingsAction action) => _canOpenWifi ? () => _openWifiProvisioning(action) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 32),
        BirdSettingsSectionLabel(switching ? '更换盒子 Wi-Fi' : '让盒子连接 Wi-Fi'),
        const SizedBox(height: 4),
        if (manual) ...[
          _primaryAction('使用手机当前 Wi-Fi', open(WifiSettingsAction.currentPhone)),
          const SizedBox(height: 24),
          const Text('其他连接方式', style: SettingsTypography.caption),
          const SizedBox(height: 4),
          _action('扫描二维码', Icons.qr_code_scanner_rounded, open(WifiSettingsAction.qr)),
          if (scan) _action('搜索附近网络', Icons.wifi_find_rounded, open(WifiSettingsAction.scan)),
          _action('手动输入 Wi-Fi', Icons.edit_outlined, open(WifiSettingsAction.manual), last: true),
        ] else
          _primaryAction('搜索附近网络', open(WifiSettingsAction.scan)),
      ],
    );
  }

  Widget _action(String label, IconData icon, VoidCallback? onTap, {bool last = false}) => BirdSettingsRow(
    title: label,
    leading: Icon(icon, size: 21, color: onTap == null ? AppColors.inkFaint : AppColors.forestPrimary),
    leadingSize: 24,
    titleColor: onTap == null ? AppColors.inkFaint : SettingsTypography.ink,
    trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.inkFaint),
    minHeight: 56,
    showDivider: !last,
    onTap: onTap,
  );

  Widget _stopSummary() {
    final state = _cubit.state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('盒子已停止直连'),
        Text(state.stoppedStaRestored == true ? '盒子已报告恢复旧 Wi-Fi' : '盒子未恢复原 Wi-Fi，可重试或选择其他网络。'),
        Text(_phoneRecovered ? '手机已重新连上盒子' : '还未确认手机是否连上盒子'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _cubit.state;
    final disabledReason = _deviceChanged
        ? 'device_changed'
        : _bleDisconnected
        ? 'ble_disconnected'
        : _recovering
        ? 'recovering_control'
        : _confirmingStop
        ? 'confirming_stop'
        : _openingWifiProvisioning
        ? 'opening_wifi_route'
        : state.phase == NetworkProvisioningPhase.readingNetworkStatus
        ? 'reading_network_status'
        : _cubit.networkOperationBusy
        ? 'box_network_busy'
        : _statusUnconfirmed
        ? 'status_not_confirmed'
        : 'available';
    if (_lastDisabledReason != disabledReason) {
      _lastDisabledReason = disabledReason;
      _dependencies?.connectionAttempts.record({'event': 'network_settings_controls', 'device_id': _deviceId, 'phase': state.phase.name, 'disabled_reason': disabledReason});
    }
    final handoff = _handoff;
    final terminal = _stopRequested && state.stoppedStaRestored != null;
    final session = _dependencies?.deviceSessionCubit.state;
    final device = session?.device;
    final businessOnline = session?.isConnected == true;
    final observedMode = switch (state.observedMode) {
      ProvisioningNetworkMode.directAp => NetworkMode.directAp,
      ProvisioningNetworkMode.infrastructureSta => NetworkMode.infrastructureSta,
      ProvisioningNetworkMode.none => NetworkMode.none,
      null => null,
    };
    final currentMode =
        observedMode ??
        device?.networkMode ??
        (_cubit.state.confirmedMode == ProvisioningNetworkMode.infrastructureSta
            ? NetworkMode.infrastructureSta
            : _cubit.state.confirmedMode == ProvisioningNetworkMode.directAp || _wasDirect
            ? NetworkMode.directAp
            : NetworkMode.unknown);
    final modeLabel = switch (currentMode) {
      NetworkMode.directAp || NetworkMode.hotspot => '盒子热点',
      NetworkMode.infrastructureSta => switch (state.observedSta?.networkKind) {
        StaNetworkKind.thisPhoneHotspot => '本机热点',
        StaNetworkKind.otherPhoneHotspot => '其他手机热点',
        StaNetworkKind.router => '路由器 Wi-Fi',
        _ => 'Wi-Fi',
      },
      NetworkMode.lan => '局域网',
      NetworkMode.manual => '手动地址',
      NetworkMode.qr => '扫码连接',
      NetworkMode.none => '未连接',
      NetworkMode.unknown => '状态待确认',
    };
    final deviceName = device?.name.trim();
    final bleName = _deviceInfo?.deviceName.trim();
    final name = deviceName != null && deviceName.isNotEmpty
        ? deviceName
        : bleName != null && bleName.isNotEmpty
        ? bleName
        : '拍鸟盒子';
    // A hotspot can report a remembered router as well. Only show the active network.
    final ssid = state.observedMode == ProvisioningNetworkMode.infrastructureSta && !_bleDisconnected && !_statusUnconfirmed ? state.observedSta?.ssid : null;
    final network = _statusUnconfirmed || (_bleDisconnected && !businessOnline)
        ? '状态待确认'
        : ssid != null && ssid.trim().isNotEmpty
        ? ssid
        : modeLabel;
    final connection = businessOnline
        ? '手机已连接'
        : session == null
        ? '手机连接待确认'
        : '手机未连接';
    final direct = currentMode == NetworkMode.directAp || currentMode == NetworkMode.hotspot;
    Widget body;
    if (_deviceChanged) {
      body = const Center(child: Text('当前设备已切换，请返回后打开新设备的网络设置。'));
    } else if (handoff != null && handoff.state.active && handoff.state.phase != DirectApHandoffPhase.directApConnected) {
      body = Column(
        children: [
          if (terminal) Padding(padding: const EdgeInsets.all(AppSpacing.md), child: _stopSummary()),
          Expanded(
            child: DirectApHandoffPanel(
              cubit: handoff,
              onOpenNativeProbe: _cubit.openNativeWifiProbe,
              onBack: () async {
                await handoff.cancel();
                if (mounted) setState(() {});
              },
            ),
          ),
        ],
      );
    } else {
      final reconnect = _deviceInfo == null && !_wasDirect && !terminal && !_stopRequested;
      body = ListView(
        key: reconnect ? const Key('network-settings-ble-reconnect') : const Key('network-settings-direct-ap'),
        padding: const EdgeInsets.all(AppSpacing.settingsPageHorizontal),
        children: [
          if (terminal) ...[
            BirdSettingsCard(child: _stopSummary()),
            const SizedBox(height: 12),
            _controlControls(),
            if (!_phoneRecovered) _action('重试验证旧网络', Icons.sync_rounded, _cubit.retryStoppedNetwork, last: true),
          ] else
            _connectionCard(name: name, network: network, connection: connection, online: businessOnline),
          if (!_bleDisconnected && state.phase == NetworkProvisioningPhase.readingNetworkStatus) const Text('正在读取盒子网络状态，读取完成后可选择网络。'),
          if (_statusUnconfirmed && !_bleDisconnected && !_recovering) TextButton(onPressed: () => unawaited(_cubit.retryNetworkStatus()), child: const Text('重新读取网络状态')),
          if (!_bleDisconnected && !_recovering && state.phase != NetworkProvisioningPhase.stoppingDirectAp) _wifiActions(switching: currentMode == NetworkMode.infrastructureSta && !_statusUnconfirmed),
          if (!terminal && direct)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Align(
                alignment: Alignment.center,
                child: TextButton.icon(
                  onPressed: _bleDisconnected || _recovering || _confirmingStop || _openingWifiProvisioning || _cubit.networkOperationBusy ? null : _stopDirectAp,
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                  label: const Text('停止盒子直连'),
                  style: TextButton.styleFrom(foregroundColor: SettingsTypography.secondary, minimumSize: const Size(48, 48)),
                ),
              ),
            ),
          if (state.phase == NetworkProvisioningPhase.stoppingDirectAp) const Text('正在停止盒子直连'),
          if (_stopRequested && state.recoveredMode == ProvisioningNetworkMode.directAp) const Text('停止直连未完成，盒子已恢复直连模式。可刷新蓝牙状态后重试，或选择其他 Wi-Fi。'),
          if (_stopRequested && state.confirmedMode == ProvisioningNetworkMode.directAp) const Text('盒子仍处于直连模式，可重新确认后停止。'),
          if (state.error != null && _controlError == null && !_bleDisconnected && !_statusUnconfirmed) const Text('未能确认连接，请检查 Wi-Fi 后重试。'),
        ],
      );
    }
    return BlocProvider.value(
      value: _cubit,
      child: BirdSettingsScaffold(title: '网络设置', body: body),
    );
  }

  Future<void> _openWifiProvisioning(WifiSettingsAction action) async {
    final info = _deviceInfo;
    if (info == null || !_canOpenWifi) return;
    setState(() => _openingWifiProvisioning = true);
    _dependencies?.connectionAttempts.record({'event': 'network_settings_route_requested', 'entry_point': action.name, 'device_id': _deviceId});
    var completing = false;
    final handoff = _handoff;
    try {
      _cubit.openWifiProvisioning(info);
      setState(() {
        _stopRequested = false;
        _phoneRecovered = false;
      });
      final navigator = Navigator.of(context);
      final confirmedMode = await navigator.push<ProvisioningNetworkMode>(
        MaterialPageRoute<ProvisioningNetworkMode>(
          builder: (routeContext) => BlocProvider.value(
            value: _cubit,
            child: StatefulBuilder(
              builder: (routeContext, setRouteState) {
                void back() => Navigator.of(routeContext).maybePop();
                final provisioning = NetworkProvisioningPage(
                  initialAction: action,
                  onBack: back,
                  onCompleted: (baseUri) async {
                    if (completing || _deviceChanged) return;
                    final state = _cubit.state;
                    final mode = state.confirmedMode;
                    final id = state.trustedDeviceId;
                    if (mode == null || id == null) return;
                    setRouteState(() => completing = true);
                    try {
                      if (handoff == null) {
                        await widget.onProvisioningCompleted?.call(ProvisioningCompletion(deviceId: id, baseUri: baseUri, networkMode: mode));
                      }
                      if (routeContext.mounted && ModalRoute.of(routeContext)?.isCurrent == true) {
                        Navigator.of(routeContext).pop(mode);
                      }
                    } catch (error) {
                      if (mounted) _cubit.completionFailed(error);
                    } finally {
                      if (routeContext.mounted) setRouteState(() => completing = false);
                    }
                  },
                  completing: completing,
                  completionLabel: '正在应用网络…',
                  phoneWifi: widget.phoneWifi ?? _dependencies?.phoneWifi,
                  demoMode: _demoMode,
                );
                return PopScope(
                  canPop: !completing,
                  child: BirdSettingsScaffold(
                    title: switch (action) {
                      WifiSettingsAction.currentPhone => '给盒子连 Wi-Fi',
                      WifiSettingsAction.qr => '扫码连接 Wi-Fi',
                      WifiSettingsAction.scan => '搜索 Wi-Fi',
                      WifiSettingsAction.manual => '手动连接 Wi-Fi',
                    },
                    onBack: back,
                    body: handoff == null
                        ? provisioning
                        : StreamBuilder<DirectApHandoffState>(
                            stream: handoff.stream,
                            initialData: handoff.state,
                            builder: (_, snapshot) => snapshot.data?.active == true && snapshot.data?.phase != DirectApHandoffPhase.directApConnected
                                ? DirectApHandoffPanel(cubit: handoff, onOpenNativeProbe: _cubit.openNativeWifiProbe, onBack: back)
                                : provisioning,
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      if (!mounted) return;
      if (confirmedMode != null) _wasDirect = confirmedMode == ProvisioningNetworkMode.directAp;
      if (handoff?.state.active == true) await handoff!.cancel();
      if (!mounted) return;
      _cubit.backToMethodSelection();
      if (!_bleDisconnected && !_deviceChanged) {
        await _cubit.resumeAfterBleReconnect(info, handoffDirectAp: false, verifyBusiness: false);
      }
    } finally {
      if (mounted) setState(() => _openingWifiProvisioning = false);
    }
  }

  bool get _statusUnconfirmed => _cubit.canRetryNetworkStatus && _cubit.state.phase == NetworkProvisioningPhase.failure;
  bool get _canOpenWifi => !_bleDisconnected && !_recovering && !_deviceChanged && !_openingWifiProvisioning && !_confirmingStop && !_cubit.networkOperationBusy && !_statusUnconfirmed;
}
