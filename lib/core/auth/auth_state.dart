import 'dart:math';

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

  Session withTimezones({String? tenant, String? employee}) => Session(
        baseUrl: baseUrl,
        tenant: this.tenant,
        token: token,
        userName: userName,
        permissions: permissions,
        roles: roles,
        employeeId: employeeId,
        userId: userId,
        tenantId: tenantId,
        shiftId: shiftId,
        tenantTimezone: tenant ?? tenantTimezone,
        employeeTimezone: (employee ?? '').isEmpty ? null : employee,
        shiftStart: shiftStart,
        shiftEnd: shiftEnd,
      );

  /// Permissions are snapshotted at login (backend has no refresh endpoint).
  bool can(String permission) => permissions.contains(permission);
}

class AuthState {
  const AuthState({this.session, this.loading = true, this.baseUrl = defaultBaseUrl, this.tenant = '', this.identifier = ''});
  final Session? session;
  final bool loading;
  final String baseUrl;
  final String tenant;

  /// Email / employee code of the last successful sign-in, so the login screen
  /// only needs the password next time. Never the password itself.
  final String identifier;
}

const _store = FlutterSecureStorage();

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(const AuthState()) {
    _restore();
  }

  ApiClient? _client;
  String? _deviceId;

  /// Random per-install id. The backend keys this app's token on it, so a
  /// browser or another phone signing in no longer ends this session.
  Future<String> _installId() async {
    var id = _deviceId ?? await _store.read(key: 'deviceId');
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await _store.write(key: 'deviceId', value: id);
    }
    return _deviceId = id;
  }

  /// Client bound to the current session. Throws if signed out.
  ApiClient get client {
    final c = _client;
    if (c == null) throw ApiException('Not signed in', unauthenticated: true);
    return c;
  }

  Future<void> _restore() async {
    final baseUrl = await _store.read(key: 'baseUrl') ?? defaultBaseUrl;
    final tenant = await _store.read(key: 'tenant') ?? '';
    final identifier = await _store.read(key: 'identifier') ?? '';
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
      await _bind(s);
      state = AuthState(session: s, loading: false, baseUrl: baseUrl, tenant: tenant, identifier: identifier);
    } else {
      state = AuthState(loading: false, baseUrl: baseUrl, tenant: tenant, identifier: identifier);
    }
  }

  Future<void> _bind(Session s) async {
    final deviceId = await _installId();
    _client = ApiClient(
      deviceId: deviceId,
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
    final anon = ApiClient(baseUrl: baseUrl, tenant: tenant, deviceId: await _installId());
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
    await _store.write(key: 'identifier', value: identifier);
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
    await _bind(s);
    state = AuthState(session: s, loading: false, baseUrl: baseUrl, tenant: tenant, identifier: identifier);
  }

  /// Set by the app shell: unregisters the push token while the session still works.
  Future<void> Function()? beforeSignOut;

  Future<void> signOut({bool remote = true}) async {
    if (remote && _client != null) {
      try {
        await beforeSignOut?.call();
      } catch (_) {}
      try {
        await _client!.get('logout');
      } catch (_) {}
    }
    for (final k in ['token', 'userName', 'permissions', 'roles', 'employeeId', 'userId', 'tenantId', 'shiftId', 'tenantTz', 'employeeTz', 'shiftStart', 'shiftEnd']) {
      await _store.delete(key: k);
    }
    _client = null;
    // Company and account are kept so the next sign-in only asks for the password.
    state = AuthState(loading: false, baseUrl: state.baseUrl, tenant: state.tenant, identifier: state.identifier);
  }

  /// The tenant timezone, or an admin-set override for this employee, can change
  /// after login. Keep the session in step with the profile so every screen shows
  /// times in the right zone without a fresh sign-in.
  Future<void> applyTimezones({String? tenant, String? employee}) async {
    final s = state.session;
    if (s == null) return;
    final newTenant = (tenant ?? '').isEmpty ? s.tenantTimezone : tenant!;
    final newEmployee = (employee ?? '').isEmpty ? null : employee;
    if (newTenant == s.tenantTimezone && newEmployee == s.employeeTimezone) return;
    final next = s.withTimezones(tenant: newTenant, employee: newEmployee);
    await _store.write(key: 'tenantTz', value: next.tenantTimezone);
    await _store.write(key: 'employeeTz', value: next.employeeTimezone ?? '');
    state = AuthState(session: next, loading: false, baseUrl: state.baseUrl, tenant: state.tenant, identifier: state.identifier);
  }

  /// "Not you?" on the login screen: forget the remembered company and account.
  Future<void> forgetAccount() async {
    await _store.delete(key: 'tenant');
    await _store.delete(key: 'identifier');
    state = AuthState(loading: false, baseUrl: state.baseUrl);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) => AuthNotifier());

/// `08:30:00` or a datetime string -> `08:30`, null when absent.
String? _hhmm(dynamic v) {
  final m = RegExp(r'(\d{2}):(\d{2})').firstMatch(asStr(v).length > 8 ? asStr(v).substring(11) : asStr(v));
  return m == null ? null : '${m[1]}:${m[2]}';
}
