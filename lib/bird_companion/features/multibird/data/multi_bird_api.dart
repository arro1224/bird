import 'package:aves/bird_companion/core/network/api_client.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import '../domain/multi_bird_models.dart';
import '../domain/multi_bird_actions.dart';

class MultiBirdApi {
  MultiBirdApi(this.client);
  final ApiClient client;
  int get sessionGeneration => client.sessionGeneration;
  Uri? get baseUri => client.baseUri;

  Future<MultiBirdCapabilities> capabilities() async {
    try {
      return MultiBirdCapabilities.fromApiData(await client.get(ApiEndpoints.recognitionCapabilities));
    } on ApiException catch (error) {
      if (error.statusCode == 404) return const MultiBirdCapabilities.unsupported(MultiBirdUnsupportedReason.endpointMissing);
      rethrow;
    }
  }

  Future<MultiBirdSnapshot> snapshot(String fileId) async => MultiBirdSnapshot.fromJson(await client.get(ApiEndpoints.multiBirdRecognition(fileId)));
  Future<MultiBirdSummaryPage> summaries(String projectId, {required int expectedProjectVersion, required List<String> fileIds}) async => MultiBirdSummaryPage.fromJson(
    await client.post(ApiEndpoints.multiBirdSummaries(projectId), data: {'file_ids': fileIds, 'expected_project_version': expectedProjectVersion}),
  );
  Future<MultiBirdDecisionReceipt> decide(MultiBirdDecisionIntent intent) async => MultiBirdDecisionReceipt.fromJson(
    await client.post(
      ApiEndpoints.multiBirdDecision(intent.baseline.fileId, intent.subjectId),
      data: intent.body,
      idempotencyKey: intent.key,
    ),
  );
  Future<MultiBirdHistoryPage> history(String fileId, {required int after, int? through, required int pageSize}) async => MultiBirdHistoryPage.fromJson(
    await client.get(
      ApiEndpoints.multiBirdHistory(fileId),
      queryParameters: {'after_event_seq': after, 'page_size': pageSize, 'through_event_seq': ?through},
    ),
  );
}
