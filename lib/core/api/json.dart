/// Unwraps the `{status, message, data}` envelope.
dynamic unwrap(dynamic res) => res is Map && res.containsKey('data') ? res['data'] : res;

Map<String, dynamic> asMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> asList(dynamic v) => v is List ? v : const [];
int asInt(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
double asDouble(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
String asStr(dynamic v) => v == null ? '' : '$v';

String fmtMinutes(int m) => '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
