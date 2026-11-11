import 'dart:convert';
import 'dart:typed_data';

/// A raw HTTP response body together with its content type.
///
/// Returned by operations that can answer with several media types (for
/// example SVG or PNG chart renders) and by `FreeAstro.requestRaw`.
final class FreeAstroContent {
  /// Creates a response body wrapper.
  const FreeAstroContent({
    required this.bytes,
    required this.statusCode,
    this.contentType,
    this.headers = const {},
  });

  /// The body exactly as received.
  final Uint8List bytes;

  /// The HTTP status code.
  final int statusCode;

  /// The `content-type` header, for example `image/svg+xml`.
  final String? contentType;

  /// Response headers, with lower-case names.
  final Map<String, String> headers;

  /// The media type without parameters, in lower case (`image/png`).
  String? get mediaType {
    final type = contentType;
    if (type == null) return null;
    return type.split(';').first.trim().toLowerCase();
  }

  /// Whether the body is JSON (`application/json` or `*+json`).
  bool get isJson {
    final type = mediaType;
    return type != null &&
        (type == 'application/json' || type.endsWith('+json'));
  }

  /// Whether the body is text (`text/*`, JSON or XML, including SVG).
  bool get isText {
    final type = mediaType;
    if (type == null) return false;
    return type.startsWith('text/') ||
        isJson ||
        type == 'application/xml' ||
        type.endsWith('+xml');
  }

  /// The body decoded as UTF-8.
  String get text => utf8.decode(bytes, allowMalformed: true);

  /// The body decoded as JSON. Throws a [FormatException] if it is not JSON.
  Object? get json => bytes.isEmpty ? null : jsonDecode(text);

  @override
  String toString() =>
      'FreeAstroContent($statusCode, ${contentType ?? 'no content-type'}, '
      '${bytes.length} bytes)';
}
