import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'content.dart';
import 'exceptions.dart';
import 'generated/models.dart';
import 'generated/operations.dart';
import 'json.dart';
import 'version.dart';

part 'generated/resources.dart';

/// The production API origin.
const String freeAstroDefaultBaseUrl = 'https://api.freeastroapi.com';

/// `true` when compiled to JavaScript or WebAssembly for the browser.
const bool _isWeb = bool.fromEnvironment('dart.library.js_interop');

/// Statuses retried for every operation that is safe to replay; 429 is
/// retried for every operation.
const Set<int> _retryableStatuses = {408, 500, 502, 503, 504};

/// Per-request settings accepted by every operation through `options:`.
final class RequestOptions {
  /// Creates per-request settings. Unset values fall back to the client's.
  const RequestOptions({
    this.headers = const {},
    this.timeout,
    this.maxRetries,
    this.retry,
    this.idempotencyKey,
    this.abortTrigger,
  });

  /// Extra headers for this request. They cannot replace `x-api-key`.
  final Map<String, String> headers;

  /// Timeout for each attempt, overriding [FreeAstro.timeout].
  final Duration? timeout;

  /// Retry budget for this request, overriding [FreeAstro.maxRetries].
  final int? maxRetries;

  /// `false` disables retries for this request. `true` also retries 408,
  /// 5xx, network failures and timeouts of the side-effecting operations in
  /// [freeAstroSideEffectingOperations], which is only safe when replaying
  /// the request is harmless.
  ///
  /// When `null`, every request is retried on 429, and on 408, 500, 502,
  /// 503, 504, network failures and timeouts unless it is a side-effecting
  /// operation sent without an [idempotencyKey].
  final bool? retry;

  /// Sent as the `Idempotency-Key` header, which also makes side-effecting
  /// operations safe to retry.
  final String? idempotencyKey;

  /// Cancels the request when this future completes, throwing a
  /// [FreeAstroAbortedException]. In Flutter, complete it from `dispose()` to
  /// stop requests for screens that are gone.
  final Future<void>? abortTrigger;
}

/// The FreeAstroAPI client.
///
/// ```dart
/// final client = FreeAstro(apiKey: 'YOUR_API_KEY');
/// final cities = await client.geo.search(q: 'Paris', limit: 3);
/// client.close();
/// ```
///
/// Operations are grouped by resource following the API paths, for example
/// `client.natal.calculate`, `client.vedic.panchang` or
/// `client.western.progressions.secondary`. When an operation exists in
/// several API versions the plain name calls the latest one and older
/// versions carry a suffix (`client.vedic.chartV1`).
///
/// Do not ship an API key inside a mobile or web app: anyone can extract it.
/// Call FreeAstroAPI from your backend, or point [baseUrl] at a proxy that
/// adds the key.
final class FreeAstro extends _Resources {
  /// Creates a client.
  ///
  /// [apiKey] is sent as the `x-api-key` header. [timeout] applies to each
  /// attempt. [maxRetries] is the number of retries after the first attempt.
  /// Pass an [httpClient] to reuse connections, add logging or inject a
  /// `MockClient` in tests; the client created otherwise is closed by
  /// [close]. [headers] are added to every request.
  ///
  /// [sendClientHeaders] controls the `User-Agent` and `x-freeastro-client`
  /// identification headers. It defaults to `false` on the web, where
  /// browsers forbid setting `User-Agent` and custom headers trigger a CORS
  /// preflight that the API must allow. The API allows `x-freeastro-client`
  /// from its next release; web apps can pass `true` once that is live
  /// (browsers still drop `User-Agent`).
  factory FreeAstro({
    required String apiKey,
    String baseUrl = freeAstroDefaultBaseUrl,
    Duration timeout = const Duration(seconds: 30),
    int maxRetries = 2,
    http.Client? httpClient,
    Map<String, String> headers = const {},
    bool sendClientHeaders = !_isWeb,
  }) {
    if (apiKey.trim().isEmpty) {
      throw ArgumentError.value(apiKey, 'apiKey', 'must not be empty');
    }
    if (maxRetries < 0) {
      throw RangeError.value(maxRetries, 'maxRetries', 'must not be negative');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'must be positive');
    }
    final base = Uri.tryParse(baseUrl);
    if (base == null || !base.hasScheme || base.host.isEmpty) {
      throw ArgumentError.value(baseUrl, 'baseUrl', 'must be an absolute URL');
    }
    final transport = _Transport(
      apiKey: apiKey,
      baseUrl: baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl,
      timeout: timeout,
      maxRetries: maxRetries,
      httpClient: httpClient ?? http.Client(),
      ownsHttpClient: httpClient == null,
      headers: {
        for (final entry in headers.entries)
          entry.key.toLowerCase(): entry.value,
      },
      sendClientHeaders: sendClientHeaders,
    );
    return FreeAstro._(transport);
  }

  FreeAstro._(this._transport) : super(_transport);

  final _Transport _transport;

  /// The version of this package.
  static const String sdkVersion = packageVersion;

  /// The `User-Agent` / `x-freeastro-client` value sent by this package.
  static const String clientName = 'freeastroapi-dart/$packageVersion';

  /// The API origin requests are sent to.
  String get baseUrl => _transport.baseUrl;

  /// Timeout for each attempt.
  Duration get timeout => _transport.timeout;

  /// Number of retries after the first attempt.
  int get maxRetries => _transport.maxRetries;

  /// Calls any endpoint and returns the decoded JSON body (or the text for
  /// non-JSON responses). Use it for endpoints newer than this SDK.
  ///
  /// [query] values may be strings, numbers, booleans or lists of those;
  /// `null` values are skipped. [body] is encoded as JSON; models are
  /// encoded through their `toJson` method.
  Future<dynamic> request(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    RequestOptions? options,
  }) async {
    final content = await requestRaw(method, path,
        query: query, body: body, options: options);
    if (content.bytes.isEmpty) return null;
    if (content.isJson) return content.json;
    return content.isText ? content.text : content.bytes;
  }

  /// Like [request] but returns the raw body and its content type.
  Future<FreeAstroContent> requestRaw(
    String method,
    String path, {
    Map<String, Object?>? query,
    Object? body,
    RequestOptions? options,
    String accept = 'application/json, */*;q=0.8',
  }) =>
      _transport.content(method, path,
          query: query,
          body: body,
          hasBody: body != null,
          accept: accept,
          options: options);

  /// Closes the underlying HTTP client if this client created it.
  void close() {
    if (_transport.ownsHttpClient) _transport.httpClient.close();
  }
}

/// Runs [callback] once [future] completes, whether with a value or an error.
void _onComplete(Future<void> future, void Function() callback) {
  future.then((_) => callback(), onError: (Object _) => callback()).ignore();
}

final class _RawResponse {
  _RawResponse(this.statusCode, this.headers, this.bytes);

  final int statusCode;
  final Map<String, String> headers;
  final Uint8List bytes;

  String? get requestId => headers['x-request-id'];
}

final class _Transport {
  _Transport({
    required this.apiKey,
    required this.baseUrl,
    required this.timeout,
    required this.maxRetries,
    required this.httpClient,
    required this.ownsHttpClient,
    required this.headers,
    required this.sendClientHeaders,
  });

  final String apiKey;
  final String baseUrl;
  final Duration timeout;
  final int maxRetries;
  final http.Client httpClient;
  final bool ownsHttpClient;
  final Map<String, String> headers;
  final bool sendClientHeaders;
  final math.Random _random = math.Random();

  static const Duration _baseDelay = Duration(milliseconds: 500);
  static const Duration _maxDelay = Duration(seconds: 8);

  /// Retry-After values above this are not waited for; the 429 is thrown.
  static const Duration _maxRetryAfter = Duration(seconds: 30);

  Future<T> json<T>(
    String method,
    String path, {
    String? operationId,
    Map<String, Object?>? query,
    Object? body,
    bool hasBody = false,
    Map<String, String>? headers,
    String accept = 'application/json',
    required T Function(Object? json) decode,
    RequestOptions? options,
  }) async {
    final response = await _execute(method, path,
        operationId: operationId,
        query: query,
        body: body,
        hasBody: hasBody,
        headers: headers,
        accept: accept,
        options: options);
    Object? decoded;
    try {
      decoded = response.bytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bytes, allowMalformed: true));
    } on FormatException catch (error) {
      throw FreeAstroDecodeException('The response is not valid JSON',
          cause: error,
          statusCode: response.statusCode,
          body: utf8.decode(response.bytes, allowMalformed: true),
          requestId: response.requestId);
    }
    try {
      return decode(decoded);
    } on Object catch (error) {
      if (error is! FormatException && error is! TypeError) rethrow;
      throw FreeAstroDecodeException(
          'The response does not match the documented schema: $error',
          cause: error,
          statusCode: response.statusCode,
          body: decoded,
          requestId: response.requestId);
    }
  }

  Future<String> text(
    String method,
    String path, {
    String? operationId,
    Map<String, Object?>? query,
    Object? body,
    bool hasBody = false,
    Map<String, String>? headers,
    required String accept,
    RequestOptions? options,
  }) async {
    final response = await _execute(method, path,
        operationId: operationId,
        query: query,
        body: body,
        hasBody: hasBody,
        headers: headers,
        accept: accept,
        options: options);
    return utf8.decode(response.bytes, allowMalformed: true);
  }

  Future<Uint8List> bytes(
    String method,
    String path, {
    String? operationId,
    Map<String, Object?>? query,
    Object? body,
    bool hasBody = false,
    Map<String, String>? headers,
    required String accept,
    RequestOptions? options,
  }) async {
    final response = await _execute(method, path,
        operationId: operationId,
        query: query,
        body: body,
        hasBody: hasBody,
        headers: headers,
        accept: accept,
        options: options);
    return response.bytes;
  }

  Future<FreeAstroContent> content(
    String method,
    String path, {
    String? operationId,
    Map<String, Object?>? query,
    Object? body,
    bool hasBody = false,
    Map<String, String>? headers,
    required String accept,
    RequestOptions? options,
  }) async {
    final response = await _execute(method, path,
        operationId: operationId,
        query: query,
        body: body,
        hasBody: hasBody,
        headers: headers,
        accept: accept,
        options: options);
    return FreeAstroContent(
        bytes: response.bytes,
        statusCode: response.statusCode,
        contentType: response.headers['content-type'],
        headers: response.headers);
  }

  Future<void> empty(
    String method,
    String path, {
    String? operationId,
    Map<String, Object?>? query,
    Object? body,
    bool hasBody = false,
    Map<String, String>? headers,
    RequestOptions? options,
  }) async {
    await _execute(method, path,
        operationId: operationId,
        query: query,
        body: body,
        hasBody: hasBody,
        headers: headers,
        accept: '*/*',
        options: options);
  }

  Uri _uri(String path, Map<String, Object?>? query) {
    final uri = Uri.parse('$baseUrl${path.startsWith('/') ? '' : '/'}$path');
    final parameters = <String, Object>{...uri.queryParametersAll};
    if (query != null) {
      for (final entry in query.entries) {
        final value = entry.value;
        if (value == null) continue;
        if (value is Iterable<Object?>) {
          final items = [
            for (final Object? item in value)
              if (item != null) _queryValue(item),
          ];
          if (items.isNotEmpty) parameters[entry.key] = items;
        } else {
          parameters[entry.key] = _queryValue(value);
        }
      }
    }
    return parameters.isEmpty ? uri : uri.replace(queryParameters: parameters);
  }

  static String _queryValue(Object value) => switch (value) {
        final DateTime date => date.toIso8601String(),
        _ => '$value',
      };

  /// Whether [operationId] (or, for `FreeAstro.request`, the operation at
  /// [method] [path]) is in [freeAstroSideEffectingOperations].
  static bool _isSideEffecting(
      String? operationId, String method, String path) {
    if (operationId != null) {
      return freeAstroSideEffectingOperations.contains(operationId);
    }
    final bare = path.split('?').first;
    final normalized = bare.startsWith('/') ? bare : '/$bare';
    for (final op in freeAstroOperations) {
      if (op.sideEffecting && op.method == method && op.path == normalized) {
        return true;
      }
    }
    return false;
  }

  Future<_RawResponse> _execute(
    String method,
    String path, {
    String? operationId,
    Map<String, Object?>? query,
    Object? body,
    required bool hasBody,
    Map<String, String>? headers,
    required String accept,
    RequestOptions? options,
  }) async {
    final verb = method.toUpperCase();
    final uri = _uri(path, query);
    final requestHeaders = <String, String>{
      ...this.headers,
      for (final entry in (options?.headers ?? const {}).entries)
        entry.key.toLowerCase(): entry.value,
      for (final entry in (headers ?? const {}).entries)
        entry.key.toLowerCase(): entry.value,
      'accept': accept,
      'x-api-key': apiKey,
    };
    if (sendClientHeaders) {
      requestHeaders['user-agent'] = FreeAstro.clientName;
      requestHeaders['x-freeastro-client'] = FreeAstro.clientName;
    }
    final idempotencyKey = options?.idempotencyKey;
    if (idempotencyKey != null) {
      requestHeaders['idempotency-key'] = idempotencyKey;
    }
    String? encodedBody;
    if (hasBody) {
      encodedBody = jsonEncode(encodeAny(body));
      requestHeaders.putIfAbsent(
          'content-type', () => 'application/json; charset=utf-8');
    }

    final retry = options?.retry;
    final budget = retry == false ? 0 : (options?.maxRetries ?? maxRetries);
    final replaySafe = retry == true ||
        requestHeaders.containsKey('idempotency-key') ||
        !_isSideEffecting(operationId, verb, path);
    final attemptTimeout = options?.timeout ?? timeout;
    final abortTrigger = options?.abortTrigger;

    for (var attempt = 0;; attempt++) {
      final canRetry = attempt < budget;
      final _RawResponse response;
      try {
        response = await _send(verb, uri, requestHeaders, encodedBody,
            attemptTimeout, abortTrigger);
      } on FreeAstroAbortedException {
        rethrow;
      } on FreeAstroConnectionException {
        if (!canRetry || !replaySafe) rethrow;
        await _wait(_backoff(attempt), abortTrigger);
        continue;
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      final error = exceptionFromResponse(
          response.statusCode, response.headers, response.bytes);
      final status = response.statusCode;
      final retryable =
          status == 429 || (_retryableStatuses.contains(status) && replaySafe);
      if (!canRetry || !retryable) throw error;
      // Retry-After (seconds or an HTTP date) or `retry_after_ms` in the body.
      final retryAfter = error is FreeAstroRateLimitException
          ? error.retryAfter
          : parseRetryAfter(response.headers['retry-after']);
      if (retryAfter != null && retryAfter > _maxRetryAfter) throw error;
      await _wait(retryAfter ?? _backoff(attempt), abortTrigger);
    }
  }

  /// Exponential backoff (0.5 s, 1 s, 2 s... capped at 8 s) with full
  /// jitter: a random delay between zero and that value.
  Duration _backoff(int attempt) {
    final exponential = _baseDelay * math.pow(2, math.min(attempt, 16)).toInt();
    final capped = exponential > _maxDelay ? _maxDelay : exponential;
    return capped * _random.nextDouble();
  }

  Future<void> _wait(Duration delay, Future<void>? abortTrigger) async {
    if (delay <= Duration.zero) return;
    if (abortTrigger == null) return Future<void>.delayed(delay);
    final aborted = Completer<bool>();
    final timer = Timer(delay, () {
      if (!aborted.isCompleted) aborted.complete(false);
    });
    _onComplete(abortTrigger, () {
      if (!aborted.isCompleted) aborted.complete(true);
    });
    final wasAborted = await aborted.future;
    timer.cancel();
    if (wasAborted) {
      throw const FreeAstroAbortedException('The request was cancelled');
    }
  }

  Future<_RawResponse> _send(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
    Duration attemptTimeout,
    Future<void>? abortTrigger,
  ) async {
    final abort = Completer<void>();
    var timedOut = false;
    var cancelled = false;
    final timer = Timer(attemptTimeout, () {
      timedOut = true;
      if (!abort.isCompleted) abort.complete();
    });
    if (abortTrigger != null) {
      _onComplete(abortTrigger, () {
        cancelled = true;
        if (!abort.isCompleted) abort.complete();
      });
    }

    final request =
        http.AbortableRequest(method, uri, abortTrigger: abort.future);
    request.headers.addAll(headers);
    if (body != null) request.body = body;

    Never fail(Object error) {
      if (cancelled) {
        throw FreeAstroAbortedException('The request was cancelled',
            cause: error);
      }
      if (timedOut) {
        throw FreeAstroTimeoutException(
            'FreeAstroAPI did not respond within $attemptTimeout',
            timeout: attemptTimeout);
      }
      throw FreeAstroConnectionException('Unable to reach FreeAstroAPI: $error',
          cause: error);
    }

    try {
      // The abort trigger cancels clients that support it (IOClient,
      // BrowserClient); the race also covers clients that do not.
      final result = await Future.any([
        () async {
          final streamed = await httpClient.send(request);
          final bytes = await streamed.stream.toBytes();
          return _RawResponse(
              streamed.statusCode,
              {
                for (final entry in streamed.headers.entries)
                  entry.key.toLowerCase(): entry.value,
              },
              bytes);
        }(),
        abort.future
            .then<_RawResponse>((_) => throw http.RequestAbortedException(uri)),
      ]);
      return result;
    } on FreeAstroException {
      rethrow;
    } on http.ClientException catch (error) {
      fail(error);
    } on Exception catch (error) {
      // dart:io SocketException, HandshakeException, TimeoutException...
      fail(error);
    } finally {
      timer.cancel();
    }
  }
}
