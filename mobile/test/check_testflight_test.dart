import 'package:flutter_test/flutter_test.dart';

import '../tool/check_testflight.dart';

void main() {
  const appId = 'org.example.rimiam';
  final info = {
    'CFBundleIdentifier': r'$(PRODUCT_BUNDLE_IDENTIFIER)',
    'CFBundleVersion': r'$(FLUTTER_BUILD_NUMBER)',
    'CFBundleShortVersionString': r'$(FLUTTER_BUILD_NAME)',
  };
  final rights = {
    'com.apple.security.application-groups': ['group.$appId.share'],
  };
  List<String> check({
    String sdk = '26.1',
    String id = appId,
    bool bad = false,
  }) => checkRelease(
    appId: id,
    sdk: sdk,
    project: {
      'objects': {
        for (final (name, identifier, entitlement) in [
          ('Runner', appId, 'Runner/LocalTest.entitlements'),
          ('IncomingShare', '$appId.share', 'IncomingShare/Share.entitlements'),
        ])
          name: {
            'isa': 'XCBuildConfiguration',
            'name': 'Release',
            'buildSettings': {
              'PRODUCT_BUNDLE_IDENTIFIER': identifier,
              'CODE_SIGN_ENTITLEMENTS': entitlement,
              'INFOPLIST_FILE': '$name/Info.plist',
            },
          },
      },
    },
    runner: {
      ...info,
      for (final permission in [
        'FaceID',
        'Microphone',
        'Camera',
        'PhotoLibrary',
      ])
        'NS${permission}UsageDescription': 'Descrizione',
    },
    share: bad ? {} : info,
    rights: {...rights, 'aps-environment': bad ? 'development' : 'production'},
    shareRights: bad ? {} : rights,
  );
  test(
    'release host and extension share their identity, version and group',
    () {
      expect(check(), isEmpty);
      expect(check(sdk: '27.0'), isEmpty);
      expect(check(sdk: '26.0').single, contains('26.1'));
      expect(check(id: 'test.rimiam.rimiamProbe'), isNotEmpty);
      expect(check(bad: true), hasLength(3));
    },
  );
}
