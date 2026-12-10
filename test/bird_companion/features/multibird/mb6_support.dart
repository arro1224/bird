import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'support.dart';

MultiBirdSummary summaryFor(String file, int version, {int count = 4, bool truncated = false, int? total, String? species = '白鹭'}) {
  final item = Map<String, dynamic>.from((fixtureValue('summary_page_mixed')['data'] as Map)['items'][0] as Map);
  item.addAll({'file_id': file, 'photo_version': version, 'candidate_count': count, 'total_detected_count': truncated ? total : count, 'truncated': truncated});
  if (count == 0) item.addAll({'primary_subject_id': null, 'primary_display_species': null});
  if (count > 0) item['primary_display_species'] = species;
  return MultiBirdSummary.fromJson(item);
}

MultiBirdSummaryPage summaryPageFor(Map<String, int> versions, {int projectVersion = 30, String device = 'test-box-a', String project = 'test-project'}) => MultiBirdSummaryPage.fromJson({
  'device_id': device,
  'project_id': project,
  'project_version': projectVersion,
  'items': [for (final entry in versions.entries) summaryFor(entry.key, entry.value).toJson()],
});

class SummaryApi extends FakeMultiBirdApi {
  final requests = <({String project, int version, List<String> files})>[];
  Future<MultiBirdSummaryPage> Function(String project, int version, List<String> files)? query;
  @override
  Future<MultiBirdSummaryPage> summaries(String projectId, {required int expectedProjectVersion, required List<String> fileIds}) async {
    requests.add((project: projectId, version: expectedProjectVersion, files: fileIds));
    return query != null ? query!(projectId, expectedProjectVersion, fileIds) : summaryPageFor({for (final id in fileIds) id: 12}, project: projectId, projectVersion: expectedProjectVersion);
  }
}
