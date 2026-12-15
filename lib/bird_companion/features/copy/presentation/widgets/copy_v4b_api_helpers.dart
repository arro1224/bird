import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/errors/user_message_mapper.dart';

/// 友好的容量格式化（TB / GB / MB），专供 V4B 首页余量与账本使用。
String formatV4bStorageBytes(int bytes) {
  const mb = 1024 * 1024;
  const gb = 1024 * mb;
  const tb = 1024 * gb;
  if (bytes >= tb) return '${(bytes / tb).toStringAsFixed(1)} TB';
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / mb).round()} MB';
}

/// B1 安全拔卡失败文案（严格按 12-10 后端交接报告处理 409 / 503 与 details）。
///
/// 任何失败或未确认时，调用方必须保持留在当前页，绝不切入「已安全断开」。
String describeV4bSafeRemoveError(Object error) {
  if (error is ApiException) {
    final status = error.statusCode;
    final details = error.details;
    if (status == 503) {
      return '暂时无法确认相机卡和硬盘状态，请稍后再试，先别拔卡。';
    }
    if (status == 409) {
      final blockedRole = details['blocked_role']?.toString();
      final blockedLabel = switch (blockedRole) {
        'source' => '相机卡',
        'target' => '外置硬盘',
        _ => null,
      };
      final devices = details['devices'];
      if (devices is Map) {
        final srcState = (devices['source'] is Map) ? (devices['source'] as Map)['state']?.toString() : null;
        final dstState = (devices['target'] is Map) ? (devices['target'] as Map)['state']?.toString() : null;
        final srcDone = srcState == 'unmounted' || srcState == 'already_absent';
        final dstDone = dstState == 'unmounted' || dstState == 'already_absent';
        if (srcDone && !dstDone) {
          return '相机卡已安全断开，但外置硬盘正被占用，请先别拔硬盘，稍后再试。';
        }
        if (dstDone && !srcDone) {
          return '外置硬盘已安全断开，但相机卡正被占用，请先别拔相机卡，稍后再试。';
        }
      }
      if (blockedLabel != null) {
        return '还有任务在读写$blockedLabel，先别拔卡，稍后再试。';
      }
      return '还有任务在读写磁盘，先别拔卡，等忙完再试。';
    }
  }
  final mapped = UserMessageMapper.fromError(error);
  return '${mapped.title}：${mapped.message}';
}

/// B3 删除终态历史记录错误文案（严格按 12-10 交接报告处理 409 / 404）。
({String message, bool alreadyGone}) describeV4bHideHistoryError(Object error) {
  if (error is ApiException) {
    if (error.statusCode == 409) {
      return (message: '这条任务还在运行中，等结束后再删记录。', alreadyGone: false);
    }
    if (error.statusCode == 404) {
      return (message: '这条记录已经不存在了。', alreadyGone: true);
    }
  }
  final mapped = UserMessageMapper.fromError(error);
  return (message: '${mapped.title}：${mapped.message}', alreadyGone: false);
}
