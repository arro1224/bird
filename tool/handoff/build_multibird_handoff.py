"""Build the reviewed backend/board handoff. No Git writes or network access.

Run with Python 3 from this complete repository. Existing handoff guide files
are authored in outputs; normative references are copied without modification.
"""
from pathlib import Path
from hashlib import sha256
from datetime import datetime, timezone
import json
import shutil
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[2]
NAME = '项目4_多鸟识别_后端与板端交接包_20261210'
OUT = ROOT / 'outputs' / NAME
PACKAGE_ID = 'project4-multibird-handoff-20261210-r1'

def read(path):
    return json.loads((ROOT / path).read_text(encoding='utf-8-sig'))

def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')

def digest(path):
    return sha256(path.read_bytes()).hexdigest()

def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True, encoding='utf-8').strip()

def main():
    assert OUT.parent.resolve() == (ROOT / 'outputs').resolve()
    guides = ['00_先读_交接总览.md', '01_后端接口与数据清单.md', '02_板端算法与部署清单.md',
              '03_联合实施批次与验收.md', '04_交接回执模板.json', 'verify_package.py']
    missing = [name for name in guides if not (OUT / name).is_file()]
    if missing:
        # Expanded output is intentionally ignored by Git. A fresh checkout
        # recovers authored guides from the reviewed ZIP, leaving source alone.
        archive = OUT.parent / (NAME + '.zip')
        checksum = archive.with_suffix('.zip.sha256')
        assert archive.is_file() and checksum.is_file(), 'Missing handoff ZIP/SHA'
        assert digest(archive) == checksum.read_text(encoding='utf-8').split()[0], 'Handoff ZIP checksum mismatch'
        OUT.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archive) as bundle:
            for name in missing:
                target = OUT / name
                assert target.resolve().parent == OUT.resolve()
                target.write_bytes(bundle.read((Path(NAME) / name).as_posix()))
    for name in guides:
        assert (OUT / name).is_file(), name

    # Current runtime is identified by the uncommitted worktree, not HEAD alone.
    expected = {r['path']: r['sha256'] for r in read('docs/contracts/proposals/multibird-gallery-v1/supplement-1/runtime-baseline.json')['files']}
    for row in read('docs/contracts/proposals/multibird-gallery-v1/supplement-2/artifact-manifest.json')['artifacts']:
        if row['kind'].startswith('runtime_'):
            expected[row['path']] = row['sha256']
    actual = {p.relative_to(ROOT).as_posix(): digest(p) for p in (ROOT / 'lib/bird_companion').rglob('*.dart')}
    assert actual == expected, 'App source differs from the accepted S2/S3 snapshot; review before repackaging'
    for batch in ['supplement-1', 'supplement-2', 'supplement-3']:
        inventory = read('docs/contracts/proposals/multibird-gallery-v1/' + batch + '/artifact-manifest.json')
        for row in inventory['artifacts'] + inventory.get('immutable_dependencies', []) + inventory.get('immutable_contracts', []):
            assert digest(ROOT / row['path']) == row['sha256'], row['path']

    source_files = set()
    def add_tree(path):
        directory = ROOT / path
        assert directory.is_dir(), path
        source_files.update(p for p in directory.rglob('*') if p.is_file() and p.suffix not in ['.zip', '.pyc'])
    add_tree('docs/contracts/proposals/multibird-v1')
    add_tree('docs/contracts/proposals/multibird-gallery-v1')
    add_tree('docs/contracts/schemas')
    add_tree('test/contracts/multibird-v1')
    add_tree('test/contracts/multibird-gallery-v1')
    for p in (ROOT / 'docs/implementation').glob('*.md'):
        if p.name.startswith(('MB', '多鸟分类-')):
            source_files.add(p)
    for p in (ROOT / 'outputs').iterdir():
        if p.is_dir() and p.name.startswith(('MB3_', 'MB4_', 'MB5_', 'MB6_', 'MB7_', 'MB8_')):
            add_tree(p.relative_to(ROOT))
    add_tree('outputs/多鸟分类_补充3_验收_20261210')
    for path in [
        'docs/contracts/birdbox-v1.openapi.yaml', 'docs/contracts/birdbox-v1-baseline.json',
        'docs/contracts/birdbox-v1-freeze.json', 'docs/contracts/feedback-20261203-baseline.json',
        'tool/contracts/contract_validator.dart', 'tool/contracts/multibird_contract_validator.dart',
        'tool/contracts/multibird_gallery_contract_validator.dart', 'tool/contracts/verify_multibird_contracts.dart',
        'tool/contracts/verify_multibird_gallery_contracts.dart', 'tool/acceptance/verify_multibird_gallery_http.dart',
        'tool/acceptance/multibird_gallery_lab_server.dart', 'tool/acceptance/mb0_multibird_readiness.dart',
        'lib/bird_companion/core/network/api_endpoints.dart',
        'lib/bird_companion/features/multibird/domain/multi_bird_models.dart',
        'lib/bird_companion/features/multibird/data/multi_bird_api.dart',
        'lib/bird_companion/features/gallery/domain/multibird_gallery_models.dart',
        'lib/bird_companion/features/gallery/data/multibird_gallery_api.dart',
        'lib/bird_companion/features/copy/data/copy_api.dart', 'pubspec.yaml', 'pubspec.lock',
        'build/mgc2-full-tests.jsonl', 'build/mgc2-analyze.txt', 'build/mgc3-final-tests.jsonl', 'build/mgc3-analyze.txt',
    ]:
        p = ROOT / path
        assert p.is_file(), path
        source_files.add(p)
    for p in sorted(source_files):
        assert ROOT in p.resolve().parents
        target = OUT / 'reference' / p.relative_to(ROOT)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p, target)

    demo = OUT / 'demo'
    demo.mkdir(exist_ok=True)
    for p in (ROOT / 'outputs/多鸟分类_补充3_验收_20261210').iterdir():
        if p.suffix in ['.html', '.png', '.json']:
            shutil.copy2(p, demo / p.name)

    # Keep exact fixture provenance; only Snapshot needs an HTTP data envelope.
    examples = OUT / 'examples'
    examples.mkdir(exist_ok=True)
    index = []
    old = read('test/contracts/multibird-v1/fixtures.json')
    wanted = ['snapshot_four_targets', 'snapshot_zero', 'snapshot_detection_processing', 'snapshot_truncated_unknown_total',
              'decision_dictionary', 'decision_free_text', 'decision_restore_ai', 'decision_receipt',
              'summary_query', 'summary_page_mixed', 'history_first_page', 'history_second_page',
              'error_revision_changed', 'error_idempotency_key_reused']
    gallery = read('test/contracts/multibird-gallery-v1/fixtures.json')
    selected = [(x, 'multibird-v1') for x in old['cases'] if x['id'] in wanted]
    cap = next(x for x in gallery['cases'] if x['schema'] == 'CapabilitiesResponse' and x['valid'] and
               isinstance(x['value'].get('data', {}).get('multibird_gallery'), dict) and
               x['value']['data']['multibird_gallery'].get('list_filter') is True)
    selected += [(cap, 'multibird-gallery-v1')]
    selected += [(x, 'multibird-gallery-v1') for x in gallery['cases'] if x['id'] in ['page_first', 'page_continuation', 'page_empty_complete', 'page_counts_not_supported']]
    for example, protocol in selected:
        assert example['valid'] is True
        file = protocol + '__' + example['id'] + '.json'
        value = {'data': example['value']} if example['schema'] == 'Snapshot' else example['value']
        write(examples / file, value)
        index.append({'file': file, 'protocol': protocol, 'fixture_id': example['id'], 'fixture_schema': example['schema'],
                      'data_origin': 'synthetic_contract_example_not_model_or_device_evidence',
                      'http_data_envelope_added': example['schema'] == 'Snapshot'})
    write(examples / 'INDEX.json', {'schema_version': 1, 'independent_scenarios': True, 'examples': index})

    snapshot = {'schema_version': 1, 'head': git('rev-parse', 'HEAD'), 'branch': git('branch', '--show-current'),
                'source_scope': 'lib/bird_companion/**/*.dart; native/build/APK artifacts excluded',
                'uncommitted_worktree_included_in_hashes': True, 'pubspec_version': '1.14.12+179',
                'runtime_files': [{'path': p, 'sha256': h} for p, h in sorted(actual.items())],
                'apk_included': False, 'installed_apk_verified': False}
    write(OUT / 'APP_SOURCE_SNAPSHOT.json', snapshot)
    s3 = read('docs/contracts/proposals/multibird-gallery-v1/supplement-3/execution-receipt.json')
    status = {'schema_version': 1, 'package_id': PACKAGE_ID,
              'app_function_development_complete': True, 'app_local_acceptance_complete': True,
              'core_wire_contract': 'multibird-v1', 'gallery_wire_contract': 'multibird-gallery-v1',
              'core_app_profile': 'multibird-v1@app-20261209.1', 'gallery_app_profile': 'multibird-gallery-v1@app-20261210.2',
              'latest_full_suite': {'passed': 3426, 'existing_skipped': 10, 'failed': 0, 'phase': 'supplement-2'},
              'latest_related_suite': s3['validation'], 'source_runtime_files': len(actual),
              'real_backend_verified': False, 'real_board_deployment_verified': False,
              'real_android_verified': False, 'real_target_disk_verified': False, 'release_ready': False,
              'historical_titles_are_not_current_runtime_status': True,
              'handoff_stage': 'backend_board_implementation_and_joint_acceptance_pending',
              'credentials_included': False, 'original_external_attachments_included': False,
              'commit_created': False, 'pushed': False}
    write(OUT / 'APP_STATUS.json', status)
    files = sorted(p for p in OUT.rglob('*') if p.is_file() and p.name not in ['MANIFEST.json', 'PACKAGE_CHECK.json', 'SHA256SUMS.txt'] and p.suffix != '.zip')
    artifacts = [{'path': p.relative_to(OUT).as_posix(), 'sha256': digest(p), 'bytes': p.stat().st_size} for p in files]
    write(OUT / 'MANIFEST.json', {'schema_version': 1, 'package_id': PACKAGE_ID,
          'created_at': datetime.now(timezone.utc).isoformat(), 'app_runtime_changed_by_packaging': False,
          'purpose': 'Backend and board implementation handoff; no deployment/release approval', 'artifacts': artifacts})
    result = subprocess.run([sys.executable, str(OUT / 'verify_package.py')], text=True, encoding='utf-8', capture_output=True)
    check = json.loads(result.stdout)
    write(OUT / 'PACKAGE_CHECK.json', check)
    if result.returncode:
        print(result.stdout)
        raise SystemExit(result.returncode)
    (OUT / 'SHA256SUMS.txt').write_text(''.join(row['sha256'] + '  ' + row['path'] + '\n' for row in artifacts), encoding='utf-8')
    archive = OUT.parent / (NAME + '.zip')
    with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in sorted(OUT.rglob('*')):
            if p.is_file():
                z.write(p, (Path(NAME) / p.relative_to(OUT)).as_posix())
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
    archive.with_suffix('.zip.sha256').write_text(digest(archive) + '  ' + archive.name + '\n', encoding='utf-8')
    print(json.dumps({'package': str(OUT.relative_to(ROOT)), 'archive': str(archive.relative_to(ROOT)),
          'archive_bytes': archive.stat().st_size, 'references': len(source_files), 'examples': len(index), 'validation': check}, ensure_ascii=False))

if __name__ == '__main__':
    main()
