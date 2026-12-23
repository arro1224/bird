import 'package:aves/bird_companion/app/app_dependencies.dart';
import 'package:aves/bird_companion/core/media/media_asset_models.dart';
import 'package:aves/bird_companion/core/media/progressive_media_image.dart';
import 'package:aves/bird_companion/core/models/batch_models.dart';
import 'package:aves/bird_companion/features/review/presentation/review_media_context.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Use the same device-bound loader and thumbnail as the gallery for K7 covers.
class BatchCoverImage extends StatelessWidget {
  const BatchCoverImage(this.batch, {super.key, required this.fallback});
  final BatchSummary batch;
  final Widget fallback;
  @override
  Widget build(BuildContext context) {
    final thumb = batch.cover?.thumbnailUri;
    final small = thumb != null && thumb.toString().isNotEmpty;
    final uri = small ? thumb : batch.cover?.previewUri;
    if (uri == null || uri.toString().isEmpty) return fallback;
    final deps = BirdCompanionScope.maybeOf(context);
    final media = deps == null ? null : resolveReviewMediaContext(deps);
    final device = media?.deviceNamespace;
    if (device != null && batch.countsDeviceId != null && device != batch.countsDeviceId) return fallback;
    final parts = uri.pathSegments;
    if (device != null && media?.loader != null && media?.coordinator != null && parts.length == 5 && parts[2] == 'files') {
      final key = MediaAssetKey(deviceId: device, fileId: parts[3], kind: small ? MediaAssetKind.thumbnail : MediaAssetKind.preview);
      return ProgressiveMediaImage(
        descriptor: MediaAssetDescriptor(key: key, uri: uri, status: MediaAssetStatus.legacy),
        loader: media!.loader!,
        coordinator: media.coordinator!,
        allowNetworkFallback: media.allowNetworkFallback,
        fit: BoxFit.cover,
        placeholderBuilder: (_) => fallback,
        failureBuilder: (_, _, _) => fallback,
      );
    }
    return CachedNetworkImage(imageUrl: uri.toString(), fit: BoxFit.cover, placeholder: (_, _) => fallback, errorWidget: (_, _, _) => fallback);
  }
}
