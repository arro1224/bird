import 'dart:async';
import 'dart:typed_data';
import 'package:aves/bird_companion/core/diagnostics/http_request_diagnostics.dart';

import 'package:aves/bird_companion/core/network/api_exception.dart';
import 'package:aves/bird_companion/core/network/api_endpoints.dart';
import 'package:aves/bird_companion/core/models/protocol_validation.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

class ApiBinaryResponse {
  const ApiBinaryResponse({
    required this.bytes,
    this.contentDisposition,
  });

  final Uint8List bytes;
  final String? contentDisposition;
}

class SignedAssetDownloadException implements Exception {
  const SignedAssetDownloadException({this.statusCode});

  final int? statusCode;
  bool get isExpired => statusCode == 401 || statusCode == 403;

  @override
  String toString() => isExpired
      ? 'SignedAssetDownloadException: signed address expired ($statusCode)'
      : 'SignedAssetDownloadException: download failed'
            '${statusCode == null ? '' : ' ($statusCode)'}';
}

class ApiClient {
  ApiClient({Dio? dio, Dio? publicDio, Dio? assetDio})
    : _ownsDio = dio == null,
      _ownsPublicDio = publicDio == null,
      _ownsAssetDio = assetDio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 15),
              headers: const {'Accept': 'application/json'},
            ),
          ),
      _publicDio =
          publicDio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 15),
              headers: const {
                'Accept': 'application/json',
                'X-Client-Source': 'bird-companion-app',
                'X-Api-Version': 'v1',
              },
            ),
          ),
      _assetDio =
          assetDio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 30),
              sendTimeout: const Duration(seconds: 15),
            ),
          ) {
    for (final client in {_dio, _publicDio, _assetDio}) {
      client.interceptors.add(httpDiagnostics);
    }
  }

  final Dio _dio;
  final Dio _publicDio;
  final Dio _assetDio;
  final bool _ownsDio, _ownsPublicDio, _ownsAssetDio;

  /// Discard sockets created before Android changed the process network. Keep
  /// Dio options/interceptors and caller-owned test/custom adapters intact.
  void resetNetworkConnections() {
    _sessionGeneration++;
    for (final (client, owned) in [(_dio, _ownsDio), (_publicDio, _ownsPublicDio), (_assetDio, _ownsAssetDio)]) {
      if (owned && client.httpClientAdapter is IOHttpClientAdapter) {
        client.httpClientAdapter.close(force: true);
        client.httpClientAdapter = IOHttpClientAdapter();
      }
    }
  }

  final httpDiagnostics = HttpRequestDiagnostics();
  final _connectionFailureDetails = StreamController<ApiConnectionFailure>.broadcast(sync: true);
  final _authenticationFailures = StreamController<int>.broadcast();
  // Handle the failure in its current session, rather than queueing a signal
  // that could arrive after the user has switched to another box.
  final _connectionFailures = StreamController<void>.broadcast(sync: true);
  int _requestSequence = 0;

  Uri? get baseUri => _baseUri;
  int get sessionGeneration => _sessionGeneration;

  /// Credentials only apply to unsigned media endpoints on the active box.
  Map<String, String> mediaHeaders(Uri uri) {
    final base = _baseUri;
    final token = _accessToken;
    if (base == null || token == null || token.isEmpty || uri.userInfo.isNotEmpty || uri.query.isNotEmpty || uri.scheme != base.scheme || uri.host != base.host || uri.port != base.port || !ApiEndpoints.mediaPathPattern.hasMatch(uri.path)) {
      return const {};
    }
    return {'Authorization': 'Bearer $token', 'X-Api-Version': _apiVersion};
  }

  Stream<int> get authenticationFailures => _authenticationFailures.stream;
  Stream<void> get connectionFailures => _connectionFailures.stream;
  Stream<ApiConnectionFailure> get connectionFailureDetails => _connectionFailureDetails.stream;

  /// Check reachability independently of the business route. An HTTP response
  /// proves reachability, not device identity, authorization or readiness.
  Future<bool> probeReachability(Uri baseUri, CancelToken cancelToken) async {
    try {
      await _publicDio.getUri<String>(
        baseUri.resolve(ApiEndpoints.health),
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
      return true;
    } on DioException catch (error) {
      if (error.response != null) return true;
      if (ApiException.isTransportError(error)) return false;
      rethrow;
    }
  }

  /// Public device status proves reachability, not authorization. A read-only,
  /// bounded protected request verifies the restored token before handoff.
  Future<void> verifyAuthenticatedSession(CancelToken? cancelToken) async {
    await _request(() => _dio.get<Map<String, dynamic>>(ApiEndpoints.batches, queryParameters: {'page_size': 1}, cancelToken: cancelToken));
  }

  Uri? _baseUri;
  String? _accessToken;
  String _apiVersion = 'v1';
  int _sessionGeneration = 0;

  void setSession({String? accessToken, String? apiVersion}) {
    _sessionGeneration++;
    _accessToken = accessToken;
    if (apiVersion != null && apiVersion.isNotEmpty) _apiVersion = apiVersion;
    _dio.options.headers['X-Api-Version'] = _apiVersion;
    _publicDio.options.headers['X-Api-Version'] = _apiVersion;
    if (accessToken == null || accessToken.isEmpty) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $accessToken';
    }
  }

  void configure(Uri baseUri) {
    if (!baseUri.hasScheme || baseUri.host.isEmpty) {
      throw ArgumentError.value(baseUri, 'baseUri', '必须是完整的盒子服务地址，例如 http://192.168.4.1:8080。');
    }
    // Address changes supersede in-flight requests even if a caller reuses
    // the token, including an A -> B -> A address round trip.
    if (_baseUri != baseUri) _sessionGeneration++;
    _baseUri = baseUri;
    _dio.options.baseUrl = baseUri.toString().replaceFirst(RegExp(r'/$'), '');
    _dio.options.headers = {
      ..._dio.options.headers,
      'X-Client-Source': 'bird-companion-app',
      'X-Api-Version': _apiVersion,
      if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
    };
  }

  /// Clear the in-memory address as well as persisted connection metadata.
  void clearSession() {
    _sessionGeneration++;
    _baseUri = null;
    _accessToken = null;
    _dio.options.baseUrl = '';
    _dio.options.headers.remove('Authorization');
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
  }) => _request(
    () => _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: queryParameters,
      options: headers == null ? null : Options(headers: headers),
    ),
  );

  Future<Map<String, dynamic>> getUri(Uri uri, {CancelToken? cancelToken}) => _request(
    () => _publicDio.getUri<Map<String, dynamic>>(
      uri,
      cancelToken: cancelToken,
    ),
    reportAuthenticationFailure: false,
  );

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    String? idempotencyKey,
    Map<String, String>? headers,
  }) {
    final key = idempotencyKey ?? _newRequestId();
    return _request(
      () => _dio.post<Map<String, dynamic>>(
        path,
        data: data,
        options: Options(
          headers: {
            // 现有业务接口使用 X- 前缀，copy rc3 使用标准头名。
            // 同一次请求发送同一个值，兼容迁移期间的两套端点。
            'X-Idempotency-Key': key,
            'Idempotency-Key': key,
            ...?headers,
          },
        ),
      ),
    );
  }

  Future<Map<String, dynamic>> postUri(
    Uri uri, {
    Object? data,
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) => _request(
    () => _publicDio.postUri<Map<String, dynamic>>(
      uri,
      data: data,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'X-Api-Version': _apiVersion,
          'X-Idempotency-Key': idempotencyKey ?? _newRequestId(),
        },
      ),
    ),
    reportAuthenticationFailure: false,
  );

  /// Opt-in for import-analysis-v1, whose workflow siblings sit outside data.
  /// All existing calls keep their normal data-unwrapping contract.
  Future<Map<String, dynamic>> postEnvelope(String path, {required Object data, required String idempotencyKey}) => _request(
    () => _dio.post<Map<String, dynamic>>(
      path,
      data: data,
      options: Options(headers: {'X-Idempotency-Key': idempotencyKey, 'Idempotency-Key': idempotencyKey}),
    ),
    preserveEnvelope: true,
  );

  Future<Map<String, dynamic>> putJson(String path, {required Object data, required String idempotencyKey}) => _request(
    () => _dio.put<Map<String, dynamic>>(path, data: data, options: Options(headers: {'X-Idempotency-Key': idempotencyKey})),
  );

  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? headers,
  }) => _request(
    () => _dio.delete<Map<String, dynamic>>(path, options: Options(headers: headers)),
    acceptNoContent: true,
  );

  Future<Map<String, dynamic>> _request(
    Future<Response<Map<String, dynamic>>> Function() request, {
    bool reportAuthenticationFailure = true,
    bool preserveEnvelope = false,
    bool acceptNoContent = false,
  }) async {
    final sessionGeneration = _sessionGeneration;
    final requestBase = _baseUri;
    try {
      final response = await request();
      if (acceptNoContent && response.statusCode == 204) return {};
      final payload = preserveEnvelope ? response.data : unwrapResponse(response.data);
      // The active box may have changed while this request was in flight.
      final resolved = resolveMediaReferences(payload, baseUri: requestBase);
      if (resolved is Map) return Map<String, dynamic>.from(resolved);
      throw const ProtocolCompatibilityException(
        'response.data',
        '当前端点必须返回对象',
      );
    } on DioException catch (error) {
      final exception = ApiException.fromDio(error);
      if (reportAuthenticationFailure && requestBase != null && requestBase == _baseUri && sessionGeneration == _sessionGeneration && exception.isTransportFailure && !_connectionFailures.isClosed) {
        if (!_connectionFailureDetails.isClosed) {
          _connectionFailureDetails.add(
            ApiConnectionFailure(
              requestId: HttpRequestDiagnostics.requestId(error.requestOptions),
              route: HttpRequestDiagnostics.safeRoute(error.requestOptions.uri),
              errorType: error.type.name,
            ),
          );
        }
        _connectionFailures.add(null);
      }
      if (reportAuthenticationFailure && requestBase != null && requestBase == _baseUri && sessionGeneration == _sessionGeneration && !_authenticationFailures.isClosed && (exception.statusCode == 401 || exception.statusCode == 403)) {
        _authenticationFailures.add(exception.statusCode!);
      }
      throw exception;
    }
  }

  /// Downloads a short-lived signed asset without copying the REST Bearer
  /// token to a URL that may be hosted by another origin.
  Future<ApiBinaryResponse> downloadSignedBytes(Uri uri) async {
    try {
      final response = await _assetDio.getUri<List<int>>(
        uri,
        options: Options(responseType: ResponseType.bytes, extra: const {'bird_signed_asset': true}),
      );
      final data = response.data;
      if (data == null || data.isEmpty) {
        throw const SignedAssetDownloadException();
      }
      return ApiBinaryResponse(
        bytes: Uint8List.fromList(data),
        contentDisposition: response.headers.value('content-disposition'),
      );
    } on DioException catch (error) {
      // Do not retain or expose the signed URL (including its query string).
      throw SignedAssetDownloadException(
        statusCode: error.response?.statusCode,
      );
    }
  }

  String resolveMediaReference(String value) {
    return _resolveMediaString(value, _baseUri);
  }

  /// Removes the optional `{data: ...}` success envelope without assuming
  /// whether the payload is an object, list, or a 204/null response.
  static Object? unwrapResponse(Object? value) {
    if (value == null) return const <String, dynamic>{};
    if (value is Map) {
      final normalized = Map<String, dynamic>.from(value);
      if (!normalized.containsKey('data')) return normalized;
      return normalized['data'] ?? const <String, dynamic>{};
    }
    if (value is List) return List<Object?>.from(value);
    throw const ProtocolCompatibilityException(
      'response',
      '必须是对象、列表或空响应',
    );
  }

  /// Resolves only contract-defined media references and leaves signed,
  /// absolute URLs untouched.
  static Object? resolveMediaReferences(
    Object? value, {
    Uri? baseUri,
    String? key,
  }) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): resolveMediaReferences(
            entry.value,
            baseUri: baseUri,
            key: entry.key.toString(),
          ),
      };
    }
    if (value is List) {
      return value.map((item) => resolveMediaReferences(item, baseUri: baseUri)).toList(growable: false);
    }
    if (value is String && (key == 'thumb_ref' || key == 'preview_ref')) {
      return _resolveMediaString(value, baseUri);
    }
    return value;
  }

  static String _resolveMediaString(String value, Uri? baseUri) {
    final reference = Uri.tryParse(value);
    if (reference == null || reference.hasScheme || baseUri == null) {
      return value;
    }
    return baseUri.resolveUri(reference).toString();
  }

  String _newRequestId() => 'app-${DateTime.now().microsecondsSinceEpoch}-${_requestSequence++}';

  Future<void> dispose() async {
    await _connectionFailureDetails.close();
    await _connectionFailures.close();
    await _authenticationFailures.close();
    _dio.close(force: true);
    _publicDio.close(force: true);
    _assetDio.close(force: true);
  }
}
