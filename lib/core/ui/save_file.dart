// Saves downloaded bytes and shows them to the user. Phones write a temp file
// and open it with the system viewer; browsers trigger a normal file download.
export 'save_file_io.dart' if (dart.library.js_interop) 'save_file_web.dart';
