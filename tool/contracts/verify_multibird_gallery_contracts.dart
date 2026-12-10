import 'dart:convert';
import 'dart:io';
import 'multibird_gallery_contract_validator.dart';

Future<void> main(List<String> arguments) async {
  var checkRuntime = false;
  String? report;
  for (var i = 0; i < arguments.length; i++) {
    switch (arguments[i]) {
      case '--check-runtime-baseline':
        checkRuntime = true;
      case '--report':
        if (i + 1 >= arguments.length || arguments[i + 1].startsWith('--')) {
          stderr.writeln('--report needs a path');
          exitCode = 64;
          return;
        }
        report = arguments[++i];
      default:
        stderr.writeln('Usage: dart run tool/contracts/verify_multibird_gallery_contracts.dart [--check-runtime-baseline] [--report path]');
        exitCode = 64;
        return;
    }
  }
  final result = await validateMultiBirdGalleryContracts(root: Directory.current, checkRuntimeBaseline: checkRuntime);
  final text = '${const JsonEncoder.withIndent('  ').convert({...result, 'checked_at': DateTime.now().toUtc().toIso8601String()})}\n';
  if (report != null) File(report).writeAsStringSync(text);
  stdout.write(text);
  if (result['local_valid'] != true) exitCode = 1;
}
