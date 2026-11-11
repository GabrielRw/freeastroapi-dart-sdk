import 'dart:convert';
import 'dart:typed_data';

import 'package:http_parser/http_parser.dart' show parseHttpDate;

import 'generated/models.dart';

/// Base class of every exception thrown by the FreeAstroAPI client.
class FreeAstroException implements Exception {
  /// Creates an exception with a human-readable [message].
  const FreeAstroException(this.message, {this.cause});

  /// A human-readable description of the failure.
  final String message;

  /// The underlying error, if any.
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// The API answered with a non-success HTTP status.
///
/// More specific subclasses exist for the common statuses; anything else
/// (for example 402 or 413) is thrown as a plain [FreeAstroApiException].
class FreeAstroApiException extends FreeAstroException {
  /// Creates an API error.
  const FreeAstroApiException(
    super.message, {
    required this.statusCode,
    this.body,
    this.requestId,
    this.code,
    this.headers = const {},
  });

  /// The HTTP status code.
  final int statusCode;

  /// The response body: decoded JSON when the API sent JSON, otherwise the
  /// body as text (or `null` when it was empty).
  final Object? body;

  /// The request identifier (`x-request-id` header or `request_id` /
  /// `trace_id` in the body). Include it when contacting support.
  final String? requestId;

  /// The machine-readable error code from the body, when present.
  final String? code;

  /// Response headers, with lower-case names.
  final Map<String, String> headers;

  /// The body as the spec's `ErrorResponse` (`detail`, `error`, `docs`,
  /// `retry_after_ms`, `limit_info`), or `null` when it is not a JSON object.
  /// 422 bodies can instead have the `HTTPValidationError` shape; see
  /// [FreeAstroValidationException.fieldErrors].
  ErrorResponse? get errorResponse {
    final data = body;
    if (data is! Map) return null;
    return ErrorResponse.fromJson(
        data.map((key, value) => MapEntry('$key', value)));
  }

  @override
  String toString() {
    final id = requestId == null ? '' : ', request id $requestId';
    return '$runtimeType ($statusCode$id): $message';
  }
}

/// HTTP 400 or 422: the request was rejected as invalid.
class FreeAstroValidationException extends FreeAstroApiException {
  /// Creates a validation error.
  const FreeAstroValidationException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers});

  /// Field errors from a FastAPI-style `detail` array, as
  /// `(location, message)` pairs. Empty when the body has no such array.
  List<({String location, String message})> get fieldErrors {
    final data = body;
    final detail = data is Map ? data['detail'] : null;
    if (detail is! List) return const [];
    return [
      for (final item in detail)
        if (item is Map)
          (
            location: item['loc'] is List
                ? (item['loc'] as List).join('.')
                : '${item['loc'] ?? ''}',
            message: '${item['msg'] ?? item['message'] ?? ''}',
          ),
    ];
  }
}

/// HTTP 401: the API key is missing, malformed, revoked or unknown.
class FreeAstroAuthenticationException extends FreeAstroApiException {
  /// Creates an authentication error.
  const FreeAstroAuthenticationException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers});
}

/// HTTP 403: the key is valid but not allowed to call this operation (for
/// example the plan does not include it).
class FreeAstroPermissionException extends FreeAstroApiException {
  /// Creates a permission error.
  const FreeAstroPermissionException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers});
}

/// HTTP 404: the resource (for example a report job) does not exist.
class FreeAstroNotFoundException extends FreeAstroApiException {
  /// Creates a not-found error.
  const FreeAstroNotFoundException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers});
}

/// HTTP 409: the request conflicts with the current state, for example an
/// idempotency key reused with a different body.
class FreeAstroConflictException extends FreeAstroApiException {
  /// Creates a conflict error.
  const FreeAstroConflictException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers});
}

/// HTTP 429: the rate limit or quota was exceeded.
class FreeAstroRateLimitException extends FreeAstroApiException {
  /// Creates a rate-limit error.
  const FreeAstroRateLimitException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers,
      this.retryAfter});

  /// How long the API asked to wait, from the `Retry-After` header (seconds
  /// or an HTTP date) or `retry_after_ms` in the body, when it said so. The
  /// client does not wait longer than 30 seconds: it throws this exception
  /// instead, and you can schedule the retry yourself.
  final Duration? retryAfter;
}

/// HTTP 5xx: the API failed to handle the request.
class FreeAstroServerException extends FreeAstroApiException {
  /// Creates a server error.
  const FreeAstroServerException(super.message,
      {required super.statusCode,
      super.body,
      super.requestId,
      super.code,
      super.headers});
}

/// The API could not be reached (DNS, TLS, connection reset, offline...).
class FreeAstroConnectionException extends FreeAstroException {
  /// Creates a connection error.
  const FreeAstroConnectionException(super.message, {super.cause});
}

/// No response arrived within the configured timeout.
class FreeAstroTimeoutException extends FreeAstroConnectionException {
  /// Creates a timeout error.
  const FreeAstroTimeoutException(super.message, {required this.timeout});

  /// The timeout that elapsed.
  final Duration timeout;
}

/// The request was cancelled through `RequestOptions.abortTrigger`.
class FreeAstroAbortedException extends FreeAstroException {
  /// Creates a cancellation error.
  const FreeAstroAbortedException(super.message, {super.cause});
}

/// The API answered successfully but the body did not match the documented
/// response shape. [body] holds the decoded JSON so no data is lost.
class FreeAstroDecodeException extends FreeAstroException {
  /// Creates a decoding error.
  const FreeAstroDecodeException(super.message,
      {super.cause, required this.statusCode, this.body, this.requestId});

  /// The HTTP status code of the response.
  final int statusCode;

  /// The decoded JSON body (or the text, if it was not valid JSON).
  final Object? body;

  /// The request identifier, when the API returned one.
  final String? requestId;
}

/// Builds the exception for a non-success response. Internal.
FreeAstroApiException exceptionFromResponse(
    int statusCode, Map<String, String> headers, Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  Object? body = text.isEmpty ? null : text;
  if (text.isNotEmpty) {
    try {
      body = jsonDecode(text);
    } on FormatException {
      // Keep the text body.
    }
  }
  final payload = body is Map ? body : const <String, Object?>{};
  final message = _message(payload, statusCode, text);
  final detail = payload['detail'];
  final code = _firstString(payload, const ['code', 'error_code', 'error']) ??
      (detail is Map
          ? _firstString(detail, const ['error', 'code', 'error_code'])
          : null) ??
      _firstString(payload, const ['type']);
  final requestId = headers['x-request-id'] ??
      _firstString(payload, const ['request_id', 'trace_id']);

  switch (statusCode) {
    case 400 || 422:
      return FreeAstroValidationException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
    case 401:
      return FreeAstroAuthenticationException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
    case 403:
      return FreeAstroPermissionException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
    case 404:
      return FreeAstroNotFoundException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
    case 409:
      return FreeAstroConflictException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
    case 429:
      return FreeAstroRateLimitException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers,
          retryAfter: parseRetryAfter(headers['retry-after']) ??
              _retryAfterMs(payload['retry_after_ms']));
    case >= 500:
      return FreeAstroServerException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
    default:
      return FreeAstroApiException(message,
          statusCode: statusCode,
          body: body,
          requestId: requestId,
          code: code,
          headers: headers);
  }
}

Duration? _retryAfterMs(Object? value) {
  if (value is! num || value.isNaN || value.isInfinite) return null;
  return value <= 0 ? Duration.zero : Duration(milliseconds: value.round());
}

String? _firstString(Map<Object?, Object?> payload, List<String> keys) {
  for (final key in keys) {
    final value = payload[key];
    if (value is String && value.trim().isNotEmpty) return value;
  }
  return null;
}

String _message(Map<Object?, Object?> payload, int statusCode, String text) {
  final direct = _firstString(
      payload, const ['detail', 'message', 'error', 'title', 'description']);
  if (direct != null) return direct;
  // Route errors: {"detail": {"error": "code", "message": "..."}}.
  final detail = payload['detail'];
  if (detail is Map) {
    final nested = _firstString(detail, const ['message', 'detail', 'error']);
    if (nested != null) return nested;
  }
  // FastAPI validation errors: {"detail": [{"loc": [...], "msg": "..."}]}.
  if (detail is List && detail.isNotEmpty) {
    final parts = [
      for (final item in detail.take(5))
        if (item is Map && item['msg'] != null)
          item['loc'] is List
              ? '${(item['loc'] as List).join('.')}: ${item['msg']}'
              : '${item['msg']}',
    ];
    if (parts.isNotEmpty) return parts.join('; ');
  }
  final error = payload['error'];
  if (error is Map) {
    final nested = _firstString(error, const ['message', 'detail']);
    if (nested != null) return nested;
  }
  if (payload.isEmpty && text.isNotEmpty && text.length <= 200) return text;
  return 'FreeAstroAPI request failed with status $statusCode';
}

/// Parses a `Retry-After` header (delay in seconds or an HTTP date). Internal.
Duration? parseRetryAfter(String? value, {DateTime? now}) {
  if (value == null || value.trim().isEmpty) return null;
  final trimmed = value.trim();
  final seconds = num.tryParse(trimmed);
  if (seconds != null) {
    if (seconds.isNaN || seconds < 0) return Duration.zero;
    return Duration(milliseconds: (seconds * 1000).round());
  }
  final DateTime date;
  try {
    date = parseHttpDate(trimmed);
  } on FormatException {
    return null;
  }
  final delay = date.difference((now ?? DateTime.now()).toUtc());
  return delay.isNegative ? Duration.zero : delay;
}
