import 'dart:convert';
import 'dart:io';

// A local, read-only preflight for a generated iOS host. No signing identities,
// private keys, provider credentials or Apple account access are needed.
List<String> checkRelease({
  required String appId,
  required String sdk,
  required Map<String, dynamic> project,
  required Map<String, dynamic> runner,
  required Map<String, dynamic> share,
  required Map<String, dynamic> rights,
  required Map<String, dynamic> shareRights,
}) {
  final problems = <String>[];
  final sdkParts = sdk.split('.');
  final major = int.tryParse(sdkParts.first) ?? 0;
  final minor = sdkParts.length > 1 ? int.tryParse(sdkParts[1]) ?? 0 : 0;
  if (major < 26 || (major == 26 && minor < 1)) {
    problems.add(
      'SDK iPhoneOS $sdk. Serve almeno il 26.1 per device_info_plus.',
    );
  }
  if (appId == 'test.rimiam.rimiamProbe' ||
      !RegExp(r'^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*)+$').hasMatch(appId)) {
    problems.add('Indica un identificativo di distribuzione valido.');
  }
  final releases = (project['objects'] as Map).values
      .whereType<Map>()
      .where(
        (node) =>
            node['isa'] == 'XCBuildConfiguration' && node['name'] == 'Release',
      )
      .map((node) => node['buildSettings'])
      .whereType<Map>();
  final group = 'group.$appId.share';
  for (final (name, id, info, access, entitlement) in [
    ('Runner', appId, runner, rights, 'Runner/LocalTest.entitlements'),
    (
      'IncomingShare',
      '$appId.share',
      share,
      shareRights,
      'IncomingShare/Share.entitlements',
    ),
  ]) {
    if (!releases.any(
      (settings) =>
          settings['PRODUCT_BUNDLE_IDENTIFIER'] == id &&
          settings['CODE_SIGN_ENTITLEMENTS'] == entitlement &&
          settings['INFOPLIST_FILE'] == '$name/Info.plist',
    )) {
      problems.add(
        '$name · controlla identificativo, Info.plist e permessi della build Release.',
      );
    }
    if (info['CFBundleIdentifier'] != r'$(PRODUCT_BUNDLE_IDENTIFIER)' ||
        info['CFBundleVersion'] != r'$(FLUTTER_BUILD_NUMBER)' ||
        info['CFBundleShortVersionString'] != r'$(FLUTTER_BUILD_NAME)') {
      problems.add('$name · usa versione e numero della build Flutter.');
    }
    final groups = access['com.apple.security.application-groups'];
    if (groups is! List || !groups.contains(group)) {
      problems.add('$name · manca il gruppo $group.');
    }
  }
  if (rights.containsKey('aps-environment') &&
      rights['aps-environment'] != 'production') {
    problems.add('Per TestFlight configura APNs in produzione o disattivalo.');
  }
  for (final permission in ['FaceID', 'Camera', 'Microphone', 'PhotoLibrary']) {
    final description = runner['NS${permission}UsageDescription'];
    if (description is! String || description.trim().isEmpty) {
      problems.add('Runner · manca la motivazione per $permission.');
    }
  }
  return problems;
}

Future<void> main(List<String> args) async {
  if (!Platform.isMacOS || args.length != 2) {
    stderr.writeln(
      'Su macOS usa dart run tool/check_testflight.dart <host> <app-id>.',
    );
    exitCode = 64;
    return;
  }
  Future<Map<String, dynamic>> read(String relative) async {
    final file = File('${args.first}/ios/$relative');
    final plist = await Process.run('/usr/bin/plutil', [
      '-convert',
      'json',
      '-o',
      '-',
      file.absolute.path,
    ]);
    if (plist.exitCode != 0) throw FormatException('Verifica $relative.');
    return jsonDecode(plist.stdout as String) as Map<String, dynamic>;
  }

  try {
    final probe = await Process.run('xcrun', [
      '--sdk',
      'iphoneos',
      '--show-sdk-version',
    ]);
    if (probe.exitCode != 0)
      throw const FormatException(
        'Controlla Xcode e il relativo SDK iPhoneOS.',
      );
    final problems = checkRelease(
      appId: args.last,
      sdk: (probe.stdout as String).trim(),
      project: await read('Runner.xcodeproj/project.pbxproj'),
      runner: await read('Runner/Info.plist'),
      share: await read('IncomingShare/Info.plist'),
      rights: await read('Runner/LocalTest.entitlements'),
      shareRights: await read('IncomingShare/Share.entitlements'),
    );
    if (problems.isNotEmpty) {
      for (final problem in problems) {
        stderr.writeln(problem);
      }
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'Configurazione locale coerente. Restano da verificare firma, account, archivio e distribuzione in TestFlight.',
    );
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  }
}
