import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'auth_session.dart';
import 'storage/app_storage.dart';

/// Error dari API. [errors] berisi pesan validasi per field (HTTP 422).
class ApiException implements Exception {
  ApiException(
    this.message, {
    this.statusCode,
    this.errors = const {},
    this.errorCode,
    this.data,
    this.retryAfterSeconds,
    this.isTimeout = false,
    this.isNetwork = false,
  });

  final String message;
  final int? statusCode;
  final Map<String, List<String>> errors;

  /// Kode mesin dari backend (`code`/`error`), bila ada. Dipakai untuk
  /// membedakan penyebab tanpa menebak dari teks pesan.
  final String? errorCode;

  /// Payload `data` dari body error (dipakai 503 asisten yang tetap membawa data).
  final Map<String, dynamic>? data;

  /// Nilai `Retry-After` (detik) bila server mengirimkannya dan bisa dibaca.
  final int? retryAfterSeconds;

  /// Permintaan melewati [ApiConfig.timeout] (bukan error HTTP).
  final bool isTimeout;

  /// Koneksi gagal sebelum server memberi respons HTTP.
  final bool isNetwork;

  @override
  String toString() => message;
}

/// Respons HTTP yang berhasil (2xx) beserta kode statusnya.
///
/// Beberapa endpoint membedakan 201 (baru) dan 200 (dipakai ulang), sehingga
/// body saja tidak cukup.
class ApiResponse {
  const ApiResponse({required this.statusCode, required this.body});

  final int statusCode;
  final Map<String, dynamic> body;
}

/// Wrapper tipis di atas package:http: JSON, token Bearer, dan error handling.
class ApiClient {
  ApiClient({http.Client? httpClient, String? baseUrl})
      : _http = httpClient ?? http.Client(),
        _baseUrl = baseUrl ?? ApiConfig.baseUrl {
    _token = AppStorage.instance.get('auth_token');
  }

  final http.Client _http;
  final String _baseUrl;


  String? _token;

  /// Token Sanctum hasil login; tersimpan persisten di AppStorage.
  String? get token => _token;
  set token(String? val) {
    _token = val;
    if (val != null && val.isNotEmpty) {
      AppStorage.instance.set('auth_token', val);
    } else {
      AppStorage.instance.remove('auth_token');
    }
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) {
    final params = query?.map((k, v) => MapEntry(k, '$v'))
      ?..removeWhere((_, v) => v == 'null' || v.isEmpty);
    return _send(() => _http.get(_uri(path, params), headers: _headers()));
  }

  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) {
    return _send(() => _http.post(_uri(path), headers: _headers(), body: jsonEncode(body ?? {}),
      ),
    );
  }

  /// POST yang mempertahankan kode status HTTP (201 vs 200) beserta body.
  Future<ApiResponse> postWithStatus(String path, [Map<String, dynamic>? body]) {
    return _sendResponse(() => _http.post(
          _uri(path),
          headers: _headers(),
          body: jsonEncode(body ?? {}),
        ),
    );
  }

  /// POST dengan header tambahan (mis. Idempotency-Key untuk SOS).
  Future<Map<String, dynamic>> postWithHeaders(
    String path,
    Map<String, dynamic> body,
    Map<String, String> headers,
  ) {
    return _send(() => _http.post(
          _uri(path),
          headers: {..._headers(), ...headers},
          body: jsonEncode(body),
        ),
    );
  }

  Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body) {
    return _send(() => _http.patch(_uri(path), headers: _headers(), body: jsonEncode(body)),
    );
  }

  Future<Map<String, dynamic>> put(String path, [Map<String, dynamic>? body]) {
    return _send(() => _http.put(_uri(path), headers: _headers(), body: jsonEncode(body ?? {}),
      ),
    );
  }

  Future<Map<String, dynamic>> delete(String path) {
    return _send(() => _http.delete(_uri(path), headers: _headers()));
  }


  /// Unggah berkas multipart (dokumen). Mengembalikan JSON seperti [_send].
  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required String field,
    required String filePath,
    required String filename,
    Map<String, String> fields = const {},
  }) async {
    final request = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll({
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      })
      ..fields.addAll(fields)
      ..files.add(await http.MultipartFile.fromPath(field, filePath, filename: filename),
      );

    final http.Response response;
    try {
      final streamed = await request.send().timeout(ApiConfig.timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw ApiException('Unggahan melewati batas waktu. Coba lagi.', isTimeout: true);
    } catch (_) {
      throw ApiException('Tidak dapat mengunggah berkas ke server.', isNetwork: true);
    }

    final dynamic decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    final processed = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{'data': decoded};
    if (response.statusCode >= 200 && response.statusCode < 300) return processed;

    final errors = <String, List<String>>{};
    if (processed['errors'] is Map) {
      (processed['errors'] as Map).forEach((key, value) => errors['$key'] = (value as List).map((e) => '$e').toList(),
      );
    }
    final rawCode = processed['code'] ?? processed['error_code'] ?? processed['error'];
    final errorCode = rawCode is String ? rawCode : rawCode?.toString();
    final message = processed['message'] as String? ?? 'Gagal mengunggah berkas (${response.statusCode}).';
    _handleAccountInactiveIfNeeded(
      statusCode: response.statusCode,
      errorCode: errorCode,
      message: message,
    );
    throw ApiException(
      message,
      statusCode: response.statusCode,
      errors: errors,
      errorCode: errorCode,
      data: processed['data'] is Map ? Map<String, dynamic>.from(processed['data'] as Map) : null,
    );
  }

  /// Unduh isi berkas (dokumen) dengan token Bearer.
  Future<List<int>> getBytes(String path) async {
    final http.Response response;
    try {
      response = await _http.get(_uri(path), headers: {
        'Accept': '*/*',
        if (token != null) 'Authorization': 'Bearer $token',
      },
          ).timeout(ApiConfig.timeout);
    } on TimeoutException {
      throw ApiException('Unduhan melewati batas waktu.', isTimeout: true);
    } catch (_) {
      throw ApiException('Tidak dapat mengunduh berkas.', isNetwork: true);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.bodyBytes;
    }
    if (response.statusCode == 403) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          _handleAccountInactiveIfNeeded(
            statusCode: response.statusCode,
            errorCode: decoded['code']?.toString() ?? decoded['error']?.toString(),
            message: decoded['message'] as String? ?? '',
          );
        }
      } catch (_) {}
    }
    throw ApiException('Gagal mengunduh berkas (${response.statusCode}).', statusCode: response.statusCode,
    );
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse('$_baseUrl$path');
    return query == null || query.isEmpty ? uri : uri.replace(queryParameters: query);
  }

  Map<String, String> _headers() => {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<Map<String, dynamic>> _send(Future<http.Response> Function() request,
  ) async =>
      (await _sendResponse(request)).body;

  Future<ApiResponse> _sendResponse(Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(ApiConfig.timeout);
    } on TimeoutException {
      throw ApiException('Server tidak merespons. Coba lagi.', isTimeout: true);
    } catch (_) {
      throw ApiException('Tidak dapat terhubung ke server ($_baseUrl).', isNetwork: true);
    }

    final dynamic decoded;
    try {
      decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    } on FormatException {
      // Proxy/gateway bisa membalas HTML (mis. 502/503/504), bukan JSON.
      // Untuk respons error, jangan biarkan kegagalan parse menutupi kode
      // status; untuk respons sukses, body rusak tetap harus terlihat.
      if (response.statusCode >= 200 && response.statusCode < 300) rethrow;
      return _throwApiError(response, <String, dynamic>{});
    }
    final body = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{'data': decoded};

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return ApiResponse(statusCode: response.statusCode, body: body);
    }

    return _throwApiError(response, body);
  }

  Never _throwApiError(http.Response response, Map<String, dynamic> body) {
    final errors = <String, List<String>>{};
    if (body['errors'] is Map) {
      (body['errors'] as Map).forEach((key, value) {
        errors['$key'] = (value as List).map((e) => '$e').toList();
      });
    }
    final rawCode = body['code'] ?? body['error_code'] ?? body['error'];
    final errorCode = rawCode is String ? rawCode : rawCode?.toString();
    final message = body['message'] as String? ?? 'Terjadi kesalahan (${response.statusCode}).';
    _handleAccountInactiveIfNeeded(
      statusCode: response.statusCode,
      errorCode: errorCode,
      message: message,
    );
    final retryHeader = response.headers['retry-after'];
    throw ApiException(
      message,
      statusCode: response.statusCode,
      errors: errors,
      errorCode: errorCode,
      data: body['data'] is Map ? Map<String, dynamic>.from(body['data'] as Map) : null,
      retryAfterSeconds: retryHeader == null ? null : int.tryParse(retryHeader.trim()),
    );
  }

  /// 403 `account_inactive` berarti admin menonaktifkan akun dan server sudah
  /// mencabut semua token. Tangani terpusat di sini: akhiri sesi, hapus token
  /// + seluruh data lokal, dan beri tahu UI agar mengarahkan ke login.
  void _handleAccountInactiveIfNeeded({
    required int statusCode,
    required String? errorCode,
    required String message,
  }) {
    if (statusCode != 403 || errorCode != 'account_inactive') return;
    token = null;
    AuthSession.expireAccount(message);
  }
}
