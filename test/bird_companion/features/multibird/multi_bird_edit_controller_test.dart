import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/features/multibird/domain/multi_bird_actions.dart';
import 'package:aves/bird_companion/features/multibird/presentation/multi_bird_edit_controller.dart';
import 'mb4_support.dart';
import 'support.dart';

void main() {
  late ActionRepository repo;
  late MultiBirdEditController c;
  bool current = true;
  MultiBirdEditController make() => MultiBirdEditController(repository: repo, actions: repo, snapshot: testSnapshot(), subjectId: testSnapshot().subjects[1].id, isCurrent: () => current);
  setUp(() {
    repo = ActionRepository();
    current = true;
    c = make();
  });
  tearDown(() => c.dispose());
  test('dictionary selection and free text clear an obsolete species ID', () async {
    c.change('夜鹭', id: 'night-heron');
    c.change('自定义鸟名');
    await c.save();
    expect(repo.submitted.single.speciesId, isNull);
    expect(repo.submitted.single.species, '自定义鸟名');
    expect(c.phase, MultiBirdEditPhase.saved);
  });
  test('blank input makes no request; filtered targets cannot become intents', () async {
    c.change('   ');
    await c.save();
    expect(repo.submitted, isEmpty);
    expect(c.phase, MultiBirdEditPhase.editing);
    expect(() => intentFor(subjectId: testSnapshot().subjects.last.id), throwsA(isA<MultiBirdWriteUnavailable>()));
  });
  test('restore sends null/null without photo fields', () async {
    await c.save(restoreAi: true);
    expect(repo.submitted.single.species, isNull);
    expect(repo.submitted.single.speciesId, isNull);
  });
  test('timeout locks draft and repeated clicks reuse exactly the same intent', () async {
    repo.decideWith = (_) async => throw const ApiException(message: 'timeout');
    c.change('夜鹭', id: 'night-heron');
    await c.save();
    final old = c.intent!;
    expect(c.phase, MultiBirdEditPhase.uncertain);
    c.change('另一个名字');
    expect(c.draft, '夜鹭');
    await c.save();
    expect(identical(repo.submitted.last, old), isTrue);
  });
  test('editor reopens the original target when pending write belongs to a different target', () {
    c.dispose();
    repo.pending = MultiBirdPendingWrite(intentFor(subjectId: testSnapshot().subjects.first.id));
    c = make();
    expect(c.subjectId, testSnapshot().subjects.first.id);
    expect(c.subject.ordinal, 1);
    expect(c.phase, MultiBirdEditPhase.uncertain);
  });
  test('rejected write refresh preserves draft but requires an explicit second save with a new key', () async {
    repo.decideWith = (intent) async {
      repo.pending = MultiBirdPendingWrite(intent, rejected: true);
      throw const ApiException(message: 'version', statusCode: 409);
    };
    c.change('新人工名');
    await c.save();
    final key = c.intent!.key;
    expect(c.phase, MultiBirdEditPhase.conflict);
    repo.value = testSnapshot(photoVersion: 13, snapshotVersion: 2, projectVersion: 31);
    await c.refreshConflict();
    expect(c.phase, MultiBirdEditPhase.editing);
    expect(c.draft, '新人工名');
    expect(repo.submitted, hasLength(1));
    repo.decideWith = null;
    await c.save();
    expect(repo.submitted.last.key, isNot(key));
    expect(repo.submitted.last.baseline.photoVersion, 13);
  });
  test('new revision never adopts draft by ordinal and can be explicitly discarded', () async {
    repo.decideWith = (intent) async {
      repo.pending = MultiBirdPendingWrite(intent, rejected: true);
      throw const ApiException(message: 'revision', statusCode: 409, code: 'REVISION_CHANGED');
    };
    c.change('旧目标草稿');
    await c.save();
    repo.value = testSnapshot(photoVersion: 14, revision: 'new-run');
    await c.refreshConflict();
    expect(c.phase, MultiBirdEditPhase.blocked);
    expect(c.draft, '旧目标草稿');
    expect(c.snapshot.revision, isNot('new-run'));
    expect(c.canDiscardRejected, isTrue);
    expect(await c.discardRejected(), isTrue);
    expect(repo.pending, isNull);
  });
  test('device switch prevents save and ABA cannot revive it', () async {
    current = false;
    c.invalidate();
    current = true;
    await c.save();
    expect(repo.submitted, isEmpty);
    expect(c.editable, isFalse);
  });
  test('late saved result cannot mutate an editor after device switch', () async {
    final gate = Completer<MultiBirdDecisionResult>();
    repo.decideWith = (_) => gate.future;
    final saving = c.save();
    c.invalidate();
    gate.complete(MultiBirdDecisionResult(receiptFor(c.intent!)));
    await saving;
    expect(c.phase, MultiBirdEditPhase.blocked);
    expect(c.result, isNull);
  });
  test('save has reentry protection', () async {
    final gate = Completer<MultiBirdDecisionResult>();
    repo.decideWith = (_) => gate.future;
    final first = c.save();
    await c.save();
    expect(repo.submitted, hasLength(1));
    gate.complete(MultiBirdDecisionResult(receiptFor(c.intent!)));
    await first;
  });
  test('unknown journal read after send keeps the original key, never opens a new intent', () async {
    repo.decideWith = (_) async {
      repo.failPending = true;
      throw StateError('storage failure');
    };
    await c.save();
    final intent = c.intent;
    expect(c.phase, MultiBirdEditPhase.uncertain);
    expect(c.editable, isFalse);
    expect(c.intent, same(intent));
  });
  test('closed editor ignores late completion', () async {
    final gate = Completer<MultiBirdDecisionResult>();
    repo.decideWith = (_) => gate.future;
    final first = c.save();
    c.dispose();
    gate.complete(MultiBirdDecisionResult(receiptFor(c.intent!)));
    await first;
    c = make();
  });
}
