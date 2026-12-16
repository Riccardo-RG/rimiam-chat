import 'dart:io';

import 'configure_push_host.dart' show HostChange;
part 'incoming_share_android.dart';
part 'incoming_share_apple.dart';

Future<void> configureIncomingShare(Directory host, {String? appId}) async {
  Future<void> change(String path, String needle, String replacement) async {
    final file = File('${host.path}/$path');
    final original = await file.readAsString();
    if (needle.allMatches(original).length != 1) {
      throw StateError('Template condivisione inatteso in $path');
    }
    await file.writeAsString(original.replaceFirst(needle, replacement));
  }

  await _configureAndroidShare(
    host,
    appId ?? 'test.rimiam.rimiam_probe',
    change,
  );
  await _configureAppleShare(host, appId ?? 'test.rimiam.rimiamProbe', change);
}
