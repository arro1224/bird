import 'dart:convert';
import 'dart:io';

import 'multibird_contract_validator.dart';

Future<void> main(List<String> arguments) async {
  var requireJoint = false;
  String? signoff;
  String? report;
  for (var i = 0; i < arguments.length; i++) {
    switch (arguments[i]) {
      case '--require-joint':
        requireJoint = true;
      case '--signoff' || '--report':
        final option = arguments[i];
        if (i + 1 >= arguments.length || arguments[i + 1].startsWith('--')) {
          stderr.writeln('$option requires a file path');
          exitCode = 64;
          return;
        }
        final path = arguments[++i];
        if (option == '--signoff') {
          signoff = path;
        } else {
          report = path;
        }
      default:
        stderr.writeln('Usage: dart run tool/contracts/verify_multibird_contracts.dart [--require-joint] [--signoff file] [--report file]');
        exitCode = 64;
        return;
    }
  }
  final result = await validateMultiBirdContracts(root: Directory.current, signoffPath: signoff);
  final encoded = '${const JsonEncoder.withIndent('  ').convert({...result.toJson(), 'checked_at': DateTime.now().toUtc().toIso8601String()})}\n';
  if (report != null) File(report).writeAsStringSync(encoded);
  stdout.write(encoded);
  if (!result.localValid) {
    exitCode = 1;
  } else if (requireJoint && !result.jointInputsReady) {
    exitCode = 2;
  }
}
