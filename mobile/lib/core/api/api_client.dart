import 'dart:async';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// URL del servidor. En desarrollo (emulador Android) el backend de docker compose es `10.0.2.2:3000`.
/// En producción: `flutter build apk --dart-define=API_BASE_URL=https://tu-dominio`.
const String defaultApiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:3000');

/// Error de la API con el mensaje que ya viene en español del backend.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.network = false});
  final String message;
  final int? statusCode;
  final bool network;
  @override
  String toString() => message;
}

/// El refresh token viaja en una cookie HttpOnly (`rt`, ruta `/api/auth`): se guarda en el
/// llavero del sistema (Keystore / Keychain) en lugar de archivos sueltos.
class SecureCookieStorage implements Storage {
  SecureCookieStorage([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  static const _prefix = 'commit.cookie.';

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}
  @override
  Future<String?> read(String key) => _s.read(key: '$_prefix$key');
  @override
  Future<void> write(String key, String value) => _s.write(key: '$_prefix$key', value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: '$_prefix$key');
  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final k in keys) {
      await _s.delete(key: '$_prefix$k');
    }
  }
}

/// Cliente HTTP: token de acceso en memoria, renovación automática con la cookie de refresco y
/// reintentos cuando el servidor está despertando (502/503/504).
class ApiClient {
  ApiClient({String baseUrl = defaultApiBaseUrl, CookieJar? jar, Dio? dio})
      : jar = jar ?? PersistCookieJar(storage: SecureCookieStorage()),
        dio = dio ?? Dio(BaseOptions(baseUrl: baseUrl, connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 40))) {
    this.dio.interceptors.add(CookieManager(this.jar));
    this.dio.interceptors.add(InterceptorsWrapper(onRequest: _onRequest, onError: _onError));
  }

  final Dio dio;
  final CookieJar jar;
  String? _token;
  Future<bool>? _refreshing;

  /// Verdadero mientras se reintenta porque el servidor despierta (para avisar en pantalla).
  final ValueNotifier<bool> waking = ValueNotifier(false);

  /// Se llama cuando la sesión ya no se puede renovar (cookie vencida o revocada).
  VoidCallback? onSessionExpired;

  bool get hasToken => _token != null;

  void _onRequest(RequestOptions o, RequestInterceptorHandler h) {
    final t = _token;
    if (t != null && !o.path.startsWith('/api/auth/')) o.headers['Authorization'] = 'Bearer $t';
    h.next(o);
  }

  Future<void> _onError(DioException e, ErrorInterceptorHandler h) async {
    final o = e.requestOptions;
    final status = e.response?.statusCode;

    // Servidor dormido o reiniciando: se reintenta con espera.
    final wakeable = status == 502 || status == 503 || status == 504 || (e.type == DioExceptionType.connectionError && o.method == 'GET');
    final attempt = (o.extra['wakeAttempt'] as int?) ?? 0;
    if (wakeable && attempt < 6) {
      waking.value = true;
      await Future<void>.delayed(const Duration(seconds: 4));
      o.extra['wakeAttempt'] = attempt + 1;
      try {
        final res = await dio.fetch<dynamic>(o);
        waking.value = false;
        return h.resolve(res);
      } on DioException catch (e2) {
        return h.next(e2);
      } finally {
        if (attempt + 1 >= 6) waking.value = false;
      }
    }
    waking.value = false;

    // Access token vencido: se renueva una vez y se repite el pedido.
    if (status == 401 && !o.path.startsWith('/api/auth/') && o.extra['retried'] != true) {
      if (await refresh()) {
        o.extra['retried'] = true;
        try {
          return h.resolve(await dio.fetch<dynamic>(o));
        } on DioException catch (e2) {
          return h.next(e2);
        }
      }
      onSessionExpired?.call();
    }
    h.next(e);
  }

  /// Renueva el access token con la cookie. Varias llamadas simultáneas comparten un solo pedido.
  Future<bool> refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<bool> _doRefresh() async {
    try {
      final res = await dio.post<Map<String, dynamic>>('/api/auth/refresh', data: <String, dynamic>{});
      _token = res.data!['accessToken'] as String;
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) _token = null;
      return false;
    }
  }

  Future<void> login(String email, String password) async {
    final data = await post('/api/auth/login', {'email': email, 'password': password}) as Map<String, dynamic>;
    _token = data['accessToken'] as String;
  }

  /// Crea la cuenta (las claves ya vienen generadas y cifradas) y deja la sesión abierta.
  Future<void> register(Map<String, dynamic> body) async {
    final data = await post('/api/auth/register', body) as Map<String, dynamic>;
    _token = data['accessToken'] as String;
  }

  Future<void> logout() async {
    try {
      await dio.post<void>('/api/auth/logout', data: <String, dynamic>{});
    } on DioException {
      // sin conexión: igual se cierra localmente
    } finally {
      _token = null;
      await jar.deleteAll();
    }
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) => _run(() => dio.get<dynamic>(path, queryParameters: query));
  Future<dynamic> post(String path, Object? body) => _run(() => dio.post<dynamic>(path, data: body));
  Future<dynamic> put(String path, Object? body) => _run(() => dio.put<dynamic>(path, data: body));
  Future<dynamic> delete(String path, {Map<String, dynamic>? query}) => _run(() => dio.delete<dynamic>(path, queryParameters: query));

  /// Descarga binaria (archivos cifrados).
  Future<Uint8List> getBytes(String path) async {
    final data = await _run(() => dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes)));
    return Uint8List.fromList((data as List).cast<int>());
  }

  Future<dynamic> postForm(String path, FormData form) => _run(() => dio.post<dynamic>(path, data: form));

  Future<dynamic> _run(Future<Response<dynamic>> Function() call) async {
    try {
      return (await call()).data;
    } on DioException catch (e) {
      throw _toException(e);
    }
  }

  static ApiException _toException(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    if (status == null) {
      return const ApiException('No hay conexión con el servidor. Revisa tu internet e inténtalo de nuevo.', network: true);
    }
    if (data is Map && data['message'] != null) {
      final m = data['message'];
      return ApiException(m is List ? m.join('\n') : m.toString(), statusCode: status);
    }
    return ApiException(switch (status) {
      401 => 'Email o contraseña incorrectos',
      403 => 'No tienes permiso para hacer esto',
      409 => 'Los datos cambiaron en otro dispositivo. Actualiza e inténtalo de nuevo.',
      429 => 'Demasiados intentos. Espera un momento.',
      _ => 'Algo salió mal ($status)',
    }, statusCode: status);
  }
}
