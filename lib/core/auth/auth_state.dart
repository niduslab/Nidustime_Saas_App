import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../api/json.dart';

const defaultBaseUrl = 'https://backend.nidustime.com';

class Session {
  const Session({
    required this.baseUrl,
    required this.tenant,
    required this.token,
    required this.userName,
    required this.permissions,
    required this.roles,
    this.employeeId,
    this.userId,
    this.tenantId,
    this.shiftId,
    this.tenantTimezone = 'UTC',
    this.employeeTimezone,
    this.shiftStart,
    this.shiftEnd,
  });
  final String baseUrl;
  final String tenant;
  final String token;
  final String userName;
  final Set<String> permissions;
  final List<String> roles;
  final int? employeeId;
  final int? userId;

  /// Tenant primary key (may differ from the URL slug [tenant]); used for broadcast channels.
  final String? tenantId;
  final int? shiftId;
  final String tenantTimezone;
  final String? employeeTimezone;
  final String? shiftStart; // HH:mm, from the login snapshot (current_shift)
  final String? shiftEnd;

  /// Permissions are snapshotted at login (backend has no refresh endpoint).
  bool can(String permission) => permissions.contains(permission);
}

class AuthState {
  const AuthState({this.session, this.loading = true, this.baseUrl = defaultBaseUrl, this.tenant = ''});
  final Session? session;
  final bool loading;
  final String baseUrl;
  final String tenant;
}

const _store = FlutterSecureStorage();

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(const AuthState()) {
    _restore();
  }

  ApiClient? _client;

  /// Client bound to the current session. Throws if signed out.
  ApiClient get client {
    final c = _client;
    if (c == null) throw ApiException('Not signed in', unauthenticated: true);
    return c;
  }

  Future<void> _restore() async {
    final baseUrl = await _store.read(key: 'baseUrl') ?? defaultBaseUrl;
    final tenant = await _store.read(key: 'tenant') ?? '';
    final token = await _store.read(key: 'token');
    final name = await _store.read(key: 'userName');
    final perms = await _store.read(key: 'permissions');
    final roles = await _store.read(key: 'roles');
    final empId = await _store.read(key: 'employeeId');
    final userId = await _store.read(key: 'userId');
    final tenantId = await _store.read(key: 'tenantId');
    final shiftId = await _store.read(key: 'shiftId');
    final tenantTz = await _store.read(key: 'tenantTz');
    final employeeTz = await _store.read(key: 'employeeTz');
    final shiftStart = await _store.read(key: 'shiftStart');
    final shiftEnd = await _store.read(key: 'shiftEnd');
    if (token != null && tenant.isNotEmpty && name != null) {
      final s = Session(
        baseUrl: baseUrl,
        tenant: tenant,
        token: token,
        userName: name,
        permissions: (perms ?? '').split('\n').where((e) => e.isNotEmpty).toSet(),
        roles: (roles ?? '').split('\n').where((e) => e.isNotEmpty).toList(),
        employeeId: int.tryParse(empId ?? ''),
        userId: int.tryParse(userId ?? ''),
        tenantId: (tenantId ?? '').isEmpty ? null : tenantId,
        shiftId: int.tryParse(shiftId ?? ''),
        tenantTimezone: tenantTz ?? 'UTC',
        employeeTimezone: (employeeTz ?? '').isEmpty ? null : employeeTz,
        shiftStart: (shiftStart ?? '').isEmpty ? null : shiftStart,
        shiftEnd: (shiftEnd ?? '').isEmpty ? null : shiftEnd,
      );
      _bind(s);
      state = AuthState(session: s, loading: false, baseUrl: baseUrl, tenant: tenant);
    } else {
      state = AuthState(loading: false, baseUrl: baseUrl, tenant: tenant);
    }
  }

  void _bind(Session s) {
    _client = ApiClient(
      baseUrl: s.baseUrl,
      tenant: s.tenant,
      token: s.token,
      onUnauthenticated: () => signOut(remote: false),
    );
  }

  Future<void> signIn({
    required String baseUrl,
    required String tenant,
    required String identifier,
    required String password,
  }) async {
    final isEmail = identifier.contains('@');
    final anon = ApiClient(baseUrl: baseUrl, tenant: tenant);
    final res = await anon.post('login', body: {
      isEmail ? 'email' : 'employee_code': identifier,
      'password': password,
    });
    final token = res is Map ? res['token'] as String? : null;
    final user = res is Map ? res['user'] as Map? : null;
    if (token == null || user == null) {
      throw ApiException('Server did not return a mobile token. Backend update required.');
    }
    final perms = (user['permissions'] as List? ?? const []).map((e) => e.toString()).toSet();
    final roles = (user['roles'] as List? ?? const []).map((e) => e.toString()).toList();
    final emp = user['employeeInfo'] as Map?;
    final s = Session(
      baseUrl: baseUrl,
      tenant: tenant,
      token: token,
      userName: (user['name'] ?? '').toString(),
      permissions: perms,
      roles: roles,
      employeeId: int.tryParse('${emp?['id']}'),
      userId: int.tryParse('${user['id']}'),
      tenantId: asStr((user['tenant'] as Map?)?['id']).isEmpty ? null : asStr((user['tenant'] as Map?)?['id']),
      shiftId: int.tryParse('${emp?['shift_id']}'),
      tenantTimezone: '${(user['tenantSettings'] as Map?)?['timezone'] ?? 'UTC'}',
      employeeTimezone: (emp?['timezone'] as String?)?.isNotEmpty == true ? emp!['timezone'] as String : null,
      shiftStart: _hhmm(asMap(emp?['current_shift'])['start_time']),
      shiftEnd: _hhmm(asMap(emp?['current_shift'])['end_time']),
    );
    await _store.write(key: 'baseUrl', value: baseUrl);
    await _store.write(key: 'tenant', value: tenant);
    await _store.write(key: 'token', value: token);
    await _store.write(key: 'userName', value: s.userName);
    await _store.write(key: 'permissions', value: perms.join('\n'));
    await _store.write(key: 'roles', value: roles.join('\n'));
    await _store.write(key: 'employeeId', value: s.employeeId?.toString() ?? '');
    await _store.write(key: 'userId', value: s.userId?.toString() ?? '');
    await _store.write(key: 'tenantId', value: s.tenantId ?? '');
    await _store.write(key: 'shiftId', value: s.shiftId?.toString() ?? '');
    await _store.write(key: 'tenantTz', value: s.tenantTimezone);
    await _store.write(key: 'employeeTz', value: s.employeeTimezone ?? '');
    await _store.write(key: 'shiftStart', value: s.shiftStart ?? '');
    await _store.write(key: 'shiftEnd', value: s.shiftEnd ?? '');
    _bind(s);
    state = AuthState(session: s, loading: false, baseUrl: baseUrl, tenant: tenant);
  }

  Future<void> signOut({bool remote = true}) async {
    if (remote && _client != null) {
      try {
        await _client!.get('logout');
      } catch (_) {}
    }
    for (final k in ['token', 'userName', 'permissions', 'roles', 'employeeId', 'userId', 'tenantId', 'shiftId', 'tenantTz', 'employeeTz', 'shiftStart', 'shiftEnd']) {
      await _store.delete(key: k);
    }
    _client = null;
    state = AuthState(loading: false, baseUrl: state.baseUrl, tenant: state.tenant);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) => AuthNotifier());

/// `08:30:00` or a datetime string -> `08:30`, null when absent.
String? _hhmm(dynamic v) {
  final m = RegExp(r'(\d{2}):(\d{2})').firstMatch(asStr(v).length > 8 ? asStr(v).substring(11) : asStr(v));
  return m == null ? null : '${m[1]}:${m[2]}';
}
