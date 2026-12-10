import 'package:aves/bird_companion/features/multibird/domain/multi_bird_models.dart';
import 'support.dart';

MultiBirdSnapshot manyBirds(int count, {String file = 'test-file', String revision = 'run-a', int version = 12, int projectVersion = 30}) {
  final value = testSnapshot().toJson();
  final subject = Map<String, dynamic>.from((value['subjects'] as List).first as Map);
  value.addAll({
    'file_id': file,
    'recognition_revision': revision,
    'photo_version': version,
    'project_version': projectVersion,
    'candidate_count': count,
    'total_detected_count': count,
    'primary_subject_id': count == 0 ? null : 'subject-0',
    'photo_score': null,
    'subjects': [
      for (var i = 0; i < count; i++) {...cloneJson(subject), 'subject_id': 'subject-$i', 'display_ordinal': i + 1},
    ],
  });
  return MultiBirdSnapshot.fromJson(value);
}

MultiBirdCapabilities manyBirdCapabilities() {
  final json = testCapabilities().toApiData();
  (json['multibird'] as Map)['maximum_subjects_per_photo'] = 256;
  return MultiBirdCapabilities.fromApiData(json);
}
