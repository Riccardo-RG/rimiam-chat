part of 'incoming_share_host.dart';

Future<void> _configureAndroidShare(
  Directory host,
  String appId,
  HostChange change,
) async {
  const app = 'android/app/src/main';
  final main = '$app/kotlin/${appId.replaceAll('.', '/')}/MainActivity.kt';
  const formats = [
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
    'text/plain',
    'text/markdown',
    'text/csv',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'audio/mp4',
    'audio/mpeg',
    'audio/wav',
    'audio/ogg',
    'audio/webm',
  ];
  final filters = StringBuffer();
  for (final action in ['SEND', 'SEND_MULTIPLE']) {
    filters.writeln('''
            <intent-filter>
                <action android:name="android.intent.action.$action"/>
                <category android:name="android.intent.category.DEFAULT"/>
                ${formats.map((mime) => '<data android:mimeType="$mime"/>').join('\n                ')}
            </intent-filter>''');
  }
  await change(
    '$app/AndroidManifest.xml',
    '</activity>',
    '$filters\n        </activity>',
  );
  // Deliver external shares to the live Flutter instance. A second engine
  // would have a different journal cache for the same encrypted draft.
  await change(
    '$app/AndroidManifest.xml',
    'android:launchMode="singleTop"',
    'android:launchMode="singleTask"',
  );
  await change(
    '$app/AndroidManifest.xml',
    'android:taskAffinity=""',
    'android:taskAffinity="$appId"',
  );
  const notice = 'private fun inspectNotice(intent: android.content.Intent?) {';
  await change(
    main,
    notice,
    '''$notice
        if (intent?.action == android.content.Intent.ACTION_SEND ||
            intent?.action == android.content.Intent.ACTION_SEND_MULTIPLE) return''',
  );
  const bind = 'bindPush(engine)';
  await change(main, bind, '$bind\n        incomingShare.bind(engine, intent)');
  const inspect =
      'super.onNewIntent(intent); setIntent(intent); inspectNotice(intent)';
  await change(
    main,
    inspect,
    '$inspect\n        incomingShare.inspect(intent)',
  );
  const marker = 'override fun configureFlutterEngine(';
  await change(
    main,
    marker,
    'private val incomingShare by lazy { RimiamShare(this) }\n    $marker',
  );
  await File('${host.path}/$main')
      .writeAsString(_androidShare, mode: FileMode.append);
}

// Read only explicitly granted content URIs. Never pass a source path back to
// Dart or write the exporting application's URI, name or content to disk.
const _androidShare = r'''

private class RimiamShare(private val activity: MainActivity) {
    private val session = activity.getSharedPreferences("rimiam.share", android.content.Context.MODE_PRIVATE)
    private var bridge: io.flutter.plugin.common.MethodChannel? = null
    private var pending: android.content.Intent? = null

    fun inspect(source: android.content.Intent?) {
        if (source == null || (source.action != android.content.Intent.ACTION_SEND &&
                source.action != android.content.Intent.ACTION_SEND_MULTIPLE)) return
        if (source.flags and android.content.Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        pending = android.content.Intent(source)
        // Do not feed this message back into a rebuilt Flutter engine.
        activity.intent = android.content.Intent(activity, MainActivity::class.java)
        bridge?.invokeMethod("available", null)
    }

    fun bind(engine: io.flutter.embedding.engine.FlutterEngine, initial: android.content.Intent?) {
        inspect(initial)
        val channel = io.flutter.plugin.common.MethodChannel(engine.dartExecutor.binaryMessenger, "rimiam/incoming_share")
        bridge = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "clear" -> {
                    session.edit().remove("owner").apply()
                    pending = null
                    result.success(null)
                }
                "take" -> {
                    val actor = call.arguments as? String
                    if (actor == null || actor.length != 64) { result.error("owner", null, null); return@setMethodCallHandler }
                    val previous = session.getString("owner", null)
                    session.edit().putString("owner", actor).apply()
                    val data = pending
                    pending = null
                    if (data == null) { result.success(null); return@setMethodCallHandler }
                    if (previous != actor) { result.error("owner", null, null); return@setMethodCallHandler }
                    Thread {
                        val value = try { payload(data) } catch (_: Exception) { null }
                        activity.runOnUiThread {
                            if (value == null || session.getString("owner", null) != actor)
                                result.error("invalid", null, null)
                            else result.success(value)
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun payload(data: android.content.Intent): Map<String,Any> {
        val text = data.getCharSequenceExtra(android.content.Intent.EXTRA_TEXT)?.toString() ?: ""
        require(text.length <= 12000)
        val files = mutableListOf<Map<String,Any>>()
        val key = android.content.Intent.EXTRA_STREAM
        val streams: List<android.net.Uri> = if (data.action == android.content.Intent.ACTION_SEND_MULTIPLE)
            requireNotNull(data.getParcelableArrayListExtra<android.net.Uri>(key))
        else if (data.hasExtra(key))
            listOf(requireNotNull(data.getParcelableExtra<android.net.Uri>(key)))
        else emptyList()
        require(streams.size <= 10 && (streams.isNotEmpty() || text.isNotBlank()))
        val resolver = activity.contentResolver
        var left = 8 * 1024 * 1024
        for (uri in streams) {
            require(uri.scheme == "content" && !uri.authority.isNullOrEmpty())
            // The share target never reads RIMIAM's own private FileProvider.
            require(!uri.authority!!.substringAfterLast('@').startsWith(activity.packageName + "."))
            val read = android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION
            require(data.flags and read != 0)
            require(activity.checkUriPermission(uri, android.os.Process.myPid(), android.os.Process.myUid(), read)
                == android.content.pm.PackageManager.PERMISSION_GRANTED)
            val display = android.provider.OpenableColumns.DISPLAY_NAME
            val name = resolver.query(uri, arrayOf(display), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(it.getColumnIndexOrThrow(display)) else null
            }
            val fallback = android.webkit.MimeTypeMap.getSingleton().getExtensionFromMimeType(resolver.getType(uri))
            val filename = name ?: ("Allegato." + requireNotNull(fallback))
            require(filename.length <= 255)
            val output = java.io.ByteArrayOutputStream()
            requireNotNull(resolver.openInputStream(uri)).use { input ->
                val buffer = ByteArray(16384)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    require(count > 0 && count <= left)
                    output.write(buffer,0,count)
                    left -= count
                }
            }
            require(output.size() > 0)
            files.add(mapOf("name" to filename, "bytes" to output.toByteArray()))
        }
        return mapOf("text" to text, "files" to files)
    }
}
''';
