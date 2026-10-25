import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Triggers a browser download of [bytes]. Returns an error message, or null on success.
Future<String?> saveAndOpenBytes(List<int> bytes, String filename) async {
  final type = filename.toLowerCase().endsWith('.pdf') ? 'application/pdf' : 'application/octet-stream';
  final blob = web.Blob([Uint8List.fromList(bytes).toJS].toJS, web.BlobPropertyBag(type: type));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = filename;
  a.click();
  web.URL.revokeObjectURL(url);
  return null;
}
