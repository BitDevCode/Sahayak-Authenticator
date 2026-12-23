import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sahayak/features/settings_backup/domain/diagnostic_info.dart';

void main() {
  test('diagnostic_info version constants match pubspec.yaml version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(
      match,
      isNotNull,
      reason: 'pubspec.yaml must declare version: X.Y.Z+N',
    );

    final pubspecSemver = match!.group(1)!;
    final pubspecBuild = match.group(2)!;
    expect(kSahayakAppVersion, pubspecSemver);
    expect(sahayakAppVersion, '$pubspecSemver+$pubspecBuild');
  });
}
