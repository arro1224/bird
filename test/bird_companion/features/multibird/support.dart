import 'dart:convert';
import 'dart:io';

import 'package:aves/bird_companion/core/storage/local_cache.dart';
import 'package:aves/bird_companion/features/multibird/data/multi_bird_api.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';

Map<String, dynamic> cloneJson(Map<String, dynamic> value) => jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
Map<String, dynamic> fixtureBundle() => jsonDecode(File('test/contracts/multibird-v1/fixtures.json').readAsStringSync()) as Map<String, dynamic>;
Map<String, dynamic> fixtureValue(String id) => cloneJson((fixtureBundle()['cases'] as List).cast<Map<String, dynamic>>().singleWhere((c) => c['id'] == id)['value'] as Map<String, dynamic>);
MultiBirdSnapshot testSnapshot({int photoVersion = 12, int snapshotVersion = 1, int projectVersion = 30, String? revision, int? count}) {
  final json = fixtureValue(
    count == 0
        ? 'snapshot_zero'
        : count == 1
        ? 'snapshot_single'
        : 'snapshot_four_targets',
  );
  json['photo_version'] = photoVersion;
  json['snapshot_version'] = snapshotVersion;
  json['project_version'] = projectVersion;
  if (revision != null) json['recognition_revision'] = revision;
  return MultiBirdSnapshot.fromJson(json);
}

MultiBirdCapabilities testCapabilities() => MultiBirdCapabilities.fromApiData(Map<String, dynamic>.from(fixtureValue('capabilities_supported')['data'] as Map));

class FakeMultiBirdApi implements MultiBirdApi {
  int generation = 0;
  Uri address = Uri.parse('http://box-a.local');
  int capabilityCalls = 0, snapshotCalls = 0;
  Future<MultiBirdCapabilities> Function()? readCapabilities;
  Future<MultiBirdSnapshot> Function(String file)? readSnapshot;
  @override
  int get sessionGeneration => generation;
  @override
  Uri get baseUri => address;
  @override
  Future<MultiBirdCapabilities> capabilities() async {
    capabilityCalls++;
    return readCapabilities == null ? testCapabilities() : readCapabilities!();
  }

  @override
  Future<MultiBirdSnapshot> snapshot(String fileId) async {
    snapshotCalls++;
    return readSnapshot == null ? testSnapshot() : readSnapshot!(fileId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MemoryMultiBirdCache implements LocalCache {
  final values = <String, Object?>{};
  bool failWrites = false;
  Future<void> Function(String key, Object? value)? beforeWrite;
  @override
  T? read<T>(String key) => values[key] as T?;
  @override
  Future<void> write(String key, Object? value) async {
    await beforeWrite?.call(key, value);
    if (failWrites) throw StateError('test storage unavailable');
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async => values.remove(key);
  @override
  List<String> keysWithPrefix(String prefix) => values.keys.where((key) => key.startsWith(prefix)).toList();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
