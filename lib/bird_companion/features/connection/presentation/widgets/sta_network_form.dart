import 'package:aves/bird_companion/app/theme/app_colors.dart';
import 'package:aves/bird_companion/app/theme/app_spacing.dart';
import 'package:aves/bird_companion/app/theme/bird_ui.dart';
import 'package:aves/bird_companion/features/connection/data/platform/phone_wifi_platform.dart';
import 'package:aves/bird_companion/features/connection/domain/provisioning_models.dart';
import 'package:aves/bird_companion/features/connection/domain/sta_network_reuse.dart';
import 'package:aves/bird_companion/features/connection/presentation/widgets/k7_device_artwork.dart';
import 'package:flutter/material.dart';

enum WifiFormScanStatus { idle, scanning, complete, failed, cancelled }

/// Read-only refreshes update their evidence without replacing the user's draft.
class StaNetworkForm extends StatefulWidget {
  const StaNetworkForm({
    super.key,
    required this.onSubmit,
    this.selectedNetwork,
    this.startWithSearch = false,
    this.initialSsid,
    this.initialHint,
    this.initialNetworkKind = StaNetworkKind.router,
    this.phoneWifi,
    this.readingPhoneWifi = false,
    this.onRefreshPhoneWifi,
    this.manualSupported = true,
    this.scanStatus = WifiFormScanStatus.idle,
    this.networks = const [],
    this.onScan,
    this.onCancelScan,
    this.savedNetwork,
    this.initialTarget,
    this.boxCurrentSsid,
    this.boxReadAt,
    this.onContinueOnCurrentNetwork,
    this.savedReuse,
    this.onReuseSavedNetwork,
  });

  final WifiScanNetwork? selectedNetwork;
  final bool startWithSearch;
  final String? initialSsid, initialHint;
  final StaNetworkKind initialNetworkKind;
  final PhoneWifiSsid? phoneWifi;
  final bool readingPhoneWifi, manualSupported;
  final VoidCallback? onRefreshPhoneWifi, onScan, onCancelScan;
  final WifiFormScanStatus scanStatus;
  final List<WifiScanNetwork> networks;

  /// Box-side STA view. Metadata only: [saved] never proves a password can be
  /// reused, and it never prefills the draft.
  final InfrastructureStaSnapshot? savedNetwork;

  /// Restores the last confirmed target after a failed join so only the password
  /// has to be retyped. Never carries a credential.
  final WifiJoinTarget? initialTarget;

  /// Non-null only when the box reports an active STA connection that can be
  /// verified directly instead of asking for the password again.
  final String? boxCurrentSsid;
  final DateTime? boxReadAt;
  final VoidCallback? onContinueOnCurrentNetwork;
  final StaSavedReuseOption? savedReuse;
  final VoidCallback? onReuseSavedNetwork;
  final ValueChanged<StaNetworkConfiguration> onSubmit;

  @override
  State<StaNetworkForm> createState() => _StaNetworkFormState();
}

class _StaNetworkFormState extends State<StaNetworkForm> {
  late final TextEditingController _ssidController;
  final TextEditingController _passwordController = TextEditingController();
  late WifiSecurity _security;
  late StaNetworkKind _networkKind;
  WifiScanNetwork? _selected;
  String? _targetBssid;
  PhoneWifiSsid? _nameEvidence;
  var _hidden = false;
  var _showPassword = false;
  var _enterAgain = false;
  late bool _picking;
  final _scroll = ScrollController();
  var _ssidEdited = false;
  var _editRevision = 0;
  var _phoneReadRevision = 0;
  String? _ssidError, _passwordError;

  @override
  void initState() {
    super.initState();
    _selected = widget.selectedNetwork;
    _picking = (widget.startWithSearch || !widget.manualSupported || widget.scanStatus != WifiFormScanStatus.idle) && _selected == null && widget.initialTarget == null;
    final target = _selected == null ? widget.initialTarget : null;
    _networkKind = target?.networkKind ?? widget.initialNetworkKind;
    final phoneSsid = _networkKind == StaNetworkKind.thisPhoneHotspot ? null : widget.phoneWifi?.ssid;
    _ssidController = TextEditingController(text: _selected?.ssid ?? target?.ssid ?? widget.initialSsid ?? phoneSsid);
    if (_selected == null && target == null && phoneSsid != null) _nameEvidence = widget.phoneWifi;
    _security = _selected?.security ?? target?.security ?? WifiSecurity.wpa2Personal;
    _targetBssid = target?.bssid;
    // A confirmed target outranks a later phone read.
    if (target != null) _ssidEdited = true;
  }

  @override
  void didUpdateWidget(covariant StaNetworkForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scanStatus != widget.scanStatus && widget.scanStatus != WifiFormScanStatus.idle) _picking = true;
    if (!oldWidget.readingPhoneWifi && widget.readingPhoneWifi) _phoneReadRevision = _editRevision;
    if (widget.phoneWifi != oldWidget.phoneWifi &&
        widget.phoneWifi?.isReadable == true &&
        _networkKind != StaNetworkKind.thisPhoneHotspot &&
        _selected == null &&
        !_ssidEdited &&
        _phoneReadRevision == _editRevision &&
        _passwordController.text.isEmpty) {
      _ssidController.text = widget.phoneWifi!.ssid!;
      _ssidError = null;
      _nameEvidence = widget.phoneWifi;
    }
    if (widget.selectedNetwork != oldWidget.selectedNetwork && widget.selectedNetwork != null) _chooseNetwork(widget.selectedNetwork!);
  }

  @override
  void dispose() {
    _passwordController.clear();
    _scroll.dispose();
    _passwordController.dispose();
    _ssidController.dispose();
    super.dispose();
  }

  void _clearPassword() {
    _passwordController.clear();
    _showPassword = false;
    _passwordError = null;
  }

  /// When the box already reports the same target the saved-config block would
  /// repeat it; the current-network continuation is the only useful action then.
  bool get _currentIsSaved => widget.boxCurrentSsid != null && widget.boxCurrentSsid == widget.savedNetwork?.ssid;

  void _chooseNetwork(WifiScanNetwork network) {
    if (network.unsupported) return;
    final sameTarget = _selected?.bssid.toUpperCase() == network.bssid.toUpperCase() && _ssidController.text == network.ssid && _security == network.security;
    if (!sameTarget) _clearPassword();
    _picking = false;
    _selected = network;
    _targetBssid = null;
    _nameEvidence = null;
    _ssidController.text = network.ssid;
    _security = network.security;
    _hidden = false;
    _ssidEdited = true;
    _ssidError = null;
    _editRevision++;
  }

  void _usePhoneName() => setState(() {
    if (_ssidController.text != widget.phoneWifi!.ssid || _selected != null || _targetBssid != null) _clearPassword();
    _ssidController.text = widget.phoneWifi!.ssid!;
    _selected = null;
    _targetBssid = null;
    _nameEvidence = widget.phoneWifi;
    _hidden = false;
    _ssidEdited = true;
    _ssidError = null;
    _editRevision++;
  });

  void _changeKind(StaNetworkKind value) => setState(() {
    if (_networkKind == value) return;
    if (value == StaNetworkKind.thisPhoneHotspot && _nameEvidence != null && _selected == null) {
      _ssidController.clear();
      _nameEvidence = null;
    }
    _ssidError = null;
    _networkKind = value;
    _clearPassword();
    _editRevision++;
  });

  void _submit() {
    if (_picking || widget.scanStatus == WifiFormScanStatus.scanning || (!widget.manualSupported && _selected == null && _targetBssid == null)) return;
    final ssid = _ssidController.text.trim();
    final password = _passwordController.text;
    final secured = _security != WifiSecurity.open;
    setState(() {
      _ssidError = ssid.isEmpty ? '请输入 Wi-Fi 名称' : null;
      _passwordError = secured && password.isEmpty ? '请输入 Wi-Fi 密码' : null;
    });
    if (_ssidError != null || _passwordError != null) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    FocusScope.of(context).unfocus();
    // A retried scan target keeps its BSSID; a manual target still sends none.
    final bssid = _selected?.bssid ?? _targetBssid;
    widget.onSubmit(
      StaNetworkConfiguration(
        provisioningMethod: bssid == null ? ProvisioningMethod.bleManual : ProvisioningMethod.bleScanSelection,
        selectionMethod: bssid == null ? WifiSelectionMethod.manual : WifiSelectionMethod.scanResult,
        ssid: ssid,
        bssid: bssid,
        security: _security,
        password: secured ? password : null,
        hidden: bssid == null && _hidden,
        networkKind: _networkKind,
      ),
    );
    _clearPassword();
    setState(() {});
  }

  void _switchView(bool picking) {
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _showPassword = false;
      _picking = picking;
    });
  }

  Widget _networkPicker(bool scanning) {
    final message = switch (widget.scanStatus) {
      WifiFormScanStatus.scanning => '正在搜索附近的 Wi-Fi…',
      WifiFormScanStatus.failed => '搜索失败，请重新搜索。',
      WifiFormScanStatus.cancelled => '已取消搜索',
      WifiFormScanStatus.complete when widget.networks.isEmpty => '附近没有找到 Wi-Fi',
      _ => null,
    };
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
      children: [
        if (message != null) Text(message),
        if (scanning) ...[
          const LinearProgressIndicator(),
          TextButton(onPressed: widget.onCancelScan, child: Text(widget.onCancelScan == null ? '正在取消搜索…' : '取消搜索')),
        ] else ...[
          for (final network in widget.networks)
            ListTile(
              key: ValueKey('wifi-result-${network.bssid}'),
              contentPadding: EdgeInsets.zero,
              enabled: !network.unsupported,
              onTap: network.unsupported
                  ? null
                  : () {
                      _switchView(false);
                      setState(() => _chooseNetwork(network));
                    },
              leading: Icon(
                network.unsupported
                    ? Icons.block_rounded
                    : network.security == WifiSecurity.open
                    ? Icons.wifi_rounded
                    : Icons.wifi_lock_rounded,
              ),
              title: Text(network.ssid.isEmpty ? '隐藏网络' : network.ssid),
              subtitle: _networkSubtitle(network),
              trailing: network.unsupported ? null : const Icon(Icons.chevron_right),
            ),
          if (widget.networks.isNotEmpty) const Divider(),
          Wrap(
            spacing: 12,
            children: [
              if (widget.onScan != null) TextButton.icon(onPressed: widget.onScan, icon: const Icon(Icons.refresh), label: const Text('重新搜索')),
              if (widget.manualSupported || _selected != null || _targetBssid != null)
                TextButton(onPressed: () => _switchView(false), child: Text(_ssidController.text.isNotEmpty || _passwordController.text.isNotEmpty ? '返回填写' : '手动输入 Wi-Fi')),
            ],
          ),
        ],
      ],
    );
  }

  Widget? _networkSubtitle(WifiScanNetwork network) {
    if (network.unsupported) return const Text('盒子不支持这个网络');
    final parts = <String>[
      if (network.security == WifiSecurity.open) '无需密码',
      if (widget.networks.any((other) => other.ssid == network.ssid && other.bssid != network.bssid))
        '信号${network.rssiDbm >= -60
            ? '强'
            : network.rssiDbm >= -75
            ? '一般'
            : '弱'} · ${network.bssid.split(':').skip(4).join(':')}',
    ];
    return parts.isEmpty ? null : Text(parts.join(' · '));
  }

  Widget _currentConnection(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Row(
      key: const ValueKey('wifi-box-current'),
      children: [
        const ExcludeSemantics(child: K7DeviceArtwork(size: 68)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('盒子当前连接', style: TextStyle(fontSize: 17, height: 1.4, color: type.bodySmall?.color)),
              const SizedBox(height: 3),
              Text(
                widget.boxCurrentSsid!,
                style: TextStyle(fontSize: 22, height: 1.3, fontWeight: FontWeight.w600, color: type.bodyLarge?.color),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _refreshPhone({bool fullLabel = false}) => TextButton.icon(
    key: const ValueKey('wifi-refresh-phone'),
    onPressed: widget.readingPhoneWifi ? null : widget.onRefreshPhoneWifi,
    icon: const Icon(Icons.refresh_rounded, size: 21),
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
    ),
    label: Text(
      widget.readingPhoneWifi
          ? '读取中'
          : fullLabel
          ? '刷新手机 Wi-Fi'
          : '刷新',
    ),
  );

  InputDecoration _field(BuildContext context, {required String hint, required IconData icon, String? error, Widget? suffix}) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = Theme.of(context).textTheme.bodySmall?.color ?? scheme.onSurfaceVariant;
    OutlineInputBorder outline(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: width),
    );
    return InputDecoration(
      filled: true,
      fillColor: scheme.brightness == Brightness.light ? AppColors.settingsSurface : scheme.surface,
      hintText: hint,
      hintStyle: TextStyle(color: secondary, fontSize: 18, fontWeight: FontWeight.w400),
      prefixIcon: Icon(icon, size: 23, color: secondary),
      suffixIcon: suffix,
      errorText: error,
      errorMaxLines: 2,
      contentPadding: const EdgeInsets.symmetric(vertical: 17, horizontal: 14),
      enabledBorder: outline(scheme.brightness == Brightness.light ? AppColors.outlineStrong : scheme.outline, 1),
      focusedBorder: outline(scheme.primary, 2),
      errorBorder: outline(scheme.error, 1.5),
      focusedErrorBorder: outline(scheme.error, 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scanning = widget.scanStatus == WifiFormScanStatus.scanning;
    if (_picking || scanning) return _networkPicker(scanning);
    final phone = widget.phoneWifi;
    final hotspot = _networkKind == StaNetworkKind.thisPhoneHotspot;
    final canRefresh = widget.onRefreshPhoneWifi != null && !hotspot && _selected == null && _targetBssid == null && (phone != null || widget.readingPhoneWifi || widget.initialHint != null);
    final canReuse = widget.savedReuse?.available == true && widget.onReuseSavedNetwork != null;
    final otherPhoneName = canRefresh && phone?.isReadable == true && widget.manualSupported && _ssidController.text != phone!.ssid;
    final saved = widget.savedNetwork;
    final scheme = Theme.of(context).colorScheme;
    final ink = Theme.of(context).textTheme.bodyLarge?.color ?? scheme.onSurface;
    final secondary = Theme.of(context).textTheme.bodySmall?.color ?? scheme.onSurfaceVariant;
    final fromPhone = _nameEvidence != null && !otherPhoneName && phone?.isReadable == true && !hotspot && !widget.readingPhoneWifi;
    final readingFailed = phone?.isReadable == false || (phone == null && widget.initialHint != null);
    // Matching names are only a hint. The box still needs to verify its live connection.
    final sameName =
        widget.boxCurrentSsid != null &&
        widget.onContinueOnCurrentNetwork != null &&
        widget.boxCurrentSsid!.trim().isNotEmpty &&
        (hotspot || (phone?.isReadable == true && phone?.ssid == widget.boxCurrentSsid && _nameEvidence != null)) &&
        _selected == null &&
        widget.initialTarget == null;
    if (sameName && !_enterAgain && _editRevision == 0 && _passwordController.text.isEmpty) {
      return ListView(
        controller: _scroll,
        padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
        children: [
          _currentConnection(context),
          const SizedBox(height: AppSpacing.lg),
          BirdButton(key: const ValueKey('wifi-continue-current'), label: '验证并继续', onPressed: widget.onContinueOnCurrentNetwork),
          TextButton(onPressed: () => setState(() => _enterAgain = true), child: const Text('切换网络或重新输入密码')),
          if (canRefresh) _refreshPhone(fullLabel: true),
        ],
      );
    }
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
      children: [
        if (widget.boxCurrentSsid != null && !sameName) ...[
          _currentConnection(context),
          const Divider(height: 40),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                fromPhone
                    ? '手机当前 Wi-Fi'
                    : hotspot
                    ? '手机热点'
                    : '要连接的 Wi-Fi',
                key: fromPhone ? const ValueKey('wifi-prefill-hint') : null,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: ink, height: 1.4),
              ),
            ),
            if (canRefresh) _refreshPhone(),
          ],
        ),
        if (hotspot)
          const Text('请先打开手机热点，再填写热点名称和密码。', key: ValueKey('wifi-hotspot-hint'))
        else if (!widget.readingPhoneWifi && readingFailed && _selected == null && _targetBssid == null)
          Text(phone?.hint ?? widget.initialHint!, key: const ValueKey('wifi-prefill-hint'))
        else if (!widget.readingPhoneWifi && otherPhoneName)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('手机已连接 ${phone.ssid}', key: const ValueKey('wifi-prefill-hint')),
              TextButton(onPressed: _usePhoneName, child: const Text('使用此名称')),
            ],
          ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          key: const ValueKey('wifi-ssid'),
          controller: _ssidController,
          readOnly: !widget.manualSupported,
          minLines: 1,
          maxLines: 2,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: ink),
          autocorrect: false,
          enableSuggestions: false,
          scrollPadding: EdgeInsets.only(bottom: MediaQuery.textScalerOf(context).scale(_security == WifiSecurity.open ? 180 : 100)),
          textInputAction: _security == WifiSecurity.open ? TextInputAction.done : TextInputAction.next,
          decoration: _field(context, hint: hotspot ? '热点名称' : 'Wi-Fi 名称', icon: Icons.wifi_rounded, error: _ssidError),
          onChanged: (_) => setState(() {
            _ssidEdited = true;
            _nameEvidence = null;
            _selected = null;
            _targetBssid = null;
            _clearPassword();
            _ssidError = null;
            _editRevision++;
          }),
        ),
        const SizedBox(height: AppSpacing.sm),

        if (_security != WifiSecurity.open)
          TextField(
            key: const ValueKey('wifi-password'),
            controller: _passwordController,
            // Reserve room below the caret for the collapsed options and submit button.
            scrollPadding: EdgeInsets.only(bottom: MediaQuery.textScalerOf(context).scale(180)),
            obscureText: !_showPassword,
            enableSuggestions: false,
            autocorrect: false,
            style: TextStyle(fontSize: 19, color: ink),
            decoration: _field(
              context,
              hint: hotspot ? '热点密码' : 'Wi-Fi 密码',
              icon: Icons.lock_outline_rounded,
              error: _passwordError,
              suffix: IconButton(
                tooltip: _showPassword ? '隐藏密码' : '显示密码',
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              ),
            ),
            onChanged: (_) {
              _editRevision++;
              if (_passwordError != null) setState(() => _passwordError = null);
            },
          )
        else
          const Text('这个网络无需密码', key: ValueKey('wifi-password')),
        if ((_selected != null || _targetBssid != null) && (widget.onScan != null || widget.networks.isNotEmpty))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () {
                _switchView(true);
                if (widget.networks.isEmpty) widget.onScan?.call();
              },
              child: const Text('换一个网络'),
            ),
          ),
        if (_targetBssid != null) const Text('已保留上次选择的网络', key: ValueKey('wifi-retried-target')),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          iconColor: scheme.onSurfaceVariant,
          collapsedIconColor: scheme.onSurfaceVariant,
          onExpansionChanged: (_) => FocusScope.of(context).unfocus(),
          title: Text(
            '更多设置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: secondary),
          ),
          childrenPadding: const EdgeInsets.symmetric(vertical: 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<WifiSecurity>(
              key: ValueKey('wifi-security-${_security.name}'),
              initialValue: _security,
              decoration: const InputDecoration(labelText: '安全类型'),
              items: WifiSecurity.values.map((value) => DropdownMenuItem(value: value, child: Text(wifiSecurityLabel(value)))).toList(),
              onChanged: !widget.manualSupported
                  ? null
                  : (value) => setState(() {
                      if (value == null || value == _security) return;
                      _security = value;
                      _selected = null;
                      _targetBssid = null;
                      _clearPassword();
                      _editRevision++;
                    }),
            ),
            if (widget.manualSupported && _selected == null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('隐藏网络'),
                value: _hidden,
                onChanged: (value) => setState(() {
                  _hidden = value;
                  _editRevision++;
                }),
              ),
            const SizedBox(height: AppSpacing.sm),
            DropdownButtonFormField<StaNetworkKind>(
              key: const ValueKey('wifi-network-kind'),
              initialValue: _networkKind,
              decoration: const InputDecoration(labelText: '网络类型'),
              items: StaNetworkKind.values.map((value) => DropdownMenuItem(value: value, child: Text(_networkKindLabel(value)))).toList(),
              onChanged: (value) {
                if (value != null) _changeKind(value);
              },
            ),

            const SizedBox(height: AppSpacing.sm),
            if (_nameEvidence != null) Text('手机 Wi-Fi · ${_formatReadTime(_nameEvidence!.readAt)} 读取', key: const ValueKey('wifi-name-evidence')),
            if (widget.boxReadAt != null && widget.boxCurrentSsid != null) Text('盒子网络 · ${_formatReadTime(widget.boxReadAt)} 读取'),
            if (widget.boxCurrentSsid != null && !sameName && widget.onContinueOnCurrentNetwork != null)
              TextButton.icon(
                key: const ValueKey('wifi-continue-current'),
                onPressed: widget.onContinueOnCurrentNetwork,
                icon: const Icon(Icons.wifi_tethering_rounded),
                label: const Text('检查盒子当前连接'),
              ),
            if (saved?.saved == true && !_currentIsSaved && !canReuse && _security != WifiSecurity.open) Text('盒子记住了${saved!.ssid == null ? '上次的网络' : '「${saved.ssid}」'}，重新连接时请填写密码。', key: const ValueKey('wifi-box-saved')),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(58),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            backgroundColor: scheme.brightness == Brightness.light ? AppColors.forestPrimary : scheme.primary,
            foregroundColor: scheme.brightness == Brightness.light ? Colors.white : scheme.onPrimary,
            textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          onPressed: !widget.manualSupported && _selected == null && _targetBssid == null ? null : _submit,
          child: const Text('让盒子连接此网络', textAlign: TextAlign.center),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (canReuse)
          TextButton.icon(
            key: const ValueKey('wifi-reuse-saved'),
            onPressed: widget.onReuseSavedNetwork,
            icon: const Icon(Icons.restore_rounded),
            label: Text(widget.savedReuse == StaSavedReuseOption.pending ? '查看上次连接结果' : '选择已保存的 Wi-Fi'),
          ),
        if (widget.onScan != null && _selected == null && _targetBssid == null)
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: secondary,
              minimumSize: const Size.fromHeight(48),
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
            ),
            onPressed: () {
              _switchView(true);
              widget.onScan!();
            },
            child: const Text('选择其他 Wi-Fi'),
          ),
      ],
    );
  }
}

String wifiSecurityLabel(WifiSecurity security) => switch (security) {
  WifiSecurity.open => '开放网络',
  WifiSecurity.wpa2Personal => 'WPA2',
  WifiSecurity.wpa3Personal => 'WPA3',
  WifiSecurity.wpa2Wpa3Transition => 'WPA2/WPA3',
};

String _formatReadTime(DateTime? value) {
  final time = value?.toLocal();
  return time == null ? '本次' : '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}';
}

String _networkKindLabel(StaNetworkKind kind) => switch (kind) {
  StaNetworkKind.router => '路由器',
  StaNetworkKind.thisPhoneHotspot => '本机热点',
  StaNetworkKind.otherPhoneHotspot => '其他手机热点',
  StaNetworkKind.unknown => '其他网络',
};
