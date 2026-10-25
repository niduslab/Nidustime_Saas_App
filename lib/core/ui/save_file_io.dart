import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Writes [bytes] to a temp file and opens it. Returns an error message, or null on success.
Future<String?> saveAndOpenBytes(List<int> bytes, String filename) async {
  final dir = await getTemporaryDirectory();
  final safe = filename.replaceAll(RegExp(r'[^\w.\-]'), '_');
  final file = File('${dir.path}/${safe.isEmpty ? 'file' : safe}');
  await file.writeAsBytes(bytes);
  final r = await OpenFilex.open(file.path);
  return r.type == ResultType.done ? null : r.message;
}
