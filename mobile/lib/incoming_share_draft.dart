import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XFile;

import 'api.dart';
import 'attachment_staging.dart';
import 'chat_journal.dart';
import 'direct_view.dart';

typedef ShareDestination = ({String name, String id, bool direct});
typedef ShareFile = ({String name, Uint8List bytes});

class IncomingShareDraft {
  IncomingShareDraft._(this.text, this.files);
  final String text;
  final List<ShareFile> files;

  // Native input is untrusted. In particular, never accept paths, a selected
  // account, a chat id or a command from a sending application.
  factory IncomingShareDraft.parse(Object? payload) {
    if (payload is! Map) throw const FormatException();
    final text = payload['text'], files = payload['files'];
    if (text is! String ||
        text.length > 12000 ||
        text.contains('\u0000') ||
        files is! List ||
        files.length > attachmentCountLimit ||
        (files.isEmpty && text.trim().isEmpty)) {
      throw const FormatException();
    }
    var remaining = attachmentByteLimit;
    final validated = <ShareFile>[];
    for (final item in files) {
      if (item is! Map) throw const FormatException();
      final name = item['name'], bytes = item['bytes'];
      if (name is! String ||
          bytes is! Uint8List ||
          bytes.isEmpty ||
          bytes.length > remaining) {
        throw const FormatException();
      }
      AttachmentStaging.validateFile(name, bytes);
      validated.add((name: name, bytes: bytes));
      remaining -= bytes.length;
    }
    return IncomingShareDraft._(text, List.unmodifiable(validated));
  }

  Future<void> prepare({
    required RimiamApi api,
    required ChatJournal journal,
    required bool Function() active,
  }) async {
    bool allowed() =>
        active() && journal.actor.isNotEmpty && api.actorId == journal.actor;
    if (!allowed()) throw const ApiError(403, 'AUTH_CONTEXT_CHANGED');
    await journal.open();
    if (!allowed()) throw const ApiError(403, 'AUTH_CONTEXT_CHANGED');
    if (!journal.acceptsImportedDraft) throw const FormatException();
    final staged = await journal.staging.stage([
      for (final file in files)
        XFile.fromData(file.bytes, name: file.name, path: file.name),
    ], existing: const []);
    try {
      if (!allowed()) throw const ApiError(403, 'AUTH_CONTEXT_CHANGED');
      // Re-read access after staging. An entry in the list does not imply
      // write access, and a member can be removed while the sheet is open.
      if (journal.direct) {
        await readDirect(api, journal.workspace, journal.actor);
      } else {
        final id = Uri.encodeComponent(journal.workspace);
        final data = await api.get('/api/v1/workspaces/$id/workspace');
        if (data['workspace']?['id'] != journal.workspace ||
            !(data['members'] as List).any(
              (m) =>
                  m['user_id'] == journal.actor &&
                  m['active'] == true &&
                  m['contributes'] == true,
            )) {
          throw const ApiError(403, 'ACCESS_DENIED');
        }
      }
      if (!allowed()) throw const ApiError(403, 'AUTH_CONTEXT_CHANGED');
    } catch (_) {
      await journal.staging.discard(staged);
      rethrow;
    }
    await journal.importDraft(
      content: text,
      attachments: staged,
      stillAllowed: allowed,
    );
  }
}
