// Internal JSON helpers shared by the generated models and resources. Not part
// of the public API.
import 'model.dart';

FormatException _mismatch(String expected, Object? value) => FormatException(
    'Expected $expected but got ${value == null ? 'null' : value.runtimeType}',
    value);

/// Decodes a JSON integer. Integral doubles such as `2.0` are accepted.
int asInt(Object? value) {
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw _mismatch('an integer', value);
}

/// Decodes a JSON number as a double.
double asDouble(Object? value) {
  if (value is num) return value.toDouble();
  throw _mismatch('a number', value);
}

/// Decodes a JSON string.
String asString(Object? value) {
  if (value is String) return value;
  throw _mismatch('a string', value);
}

/// Decodes a JSON boolean.
bool asBool(Object? value) {
  if (value is bool) return value;
  throw _mismatch('a boolean', value);
}

/// Decodes a JSON object.
Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, item) => MapEntry('$key', item));
  throw _mismatch('an object', value);
}

/// Decodes a JSON array, converting each item with [item].
List<T> asList<T>(Object? value, T Function(Object? item) item) {
  if (value is List) return [for (final element in value) item(element)];
  throw _mismatch('an array', value);
}

/// Decodes a JSON object whose values are converted with [item].
Map<String, T> asMap<T>(Object? value, T Function(Object? item) item) {
  final map = asJsonMap(value);
  return {for (final entry in map.entries) entry.key: item(entry.value)};
}

/// Returns `null` for a missing or null [value], otherwise `decode(value)`.
T? opt<T>(Object? value, T Function(Object value) decode) =>
    value == null ? null : decode(value);

/// Decodes a field the schema marks as required and non-null.
///
/// Response schemas are partly inferred from samples, so a missing or `null`
/// value falls back to [fallback] (an empty value of the field's type) instead
/// of failing the whole response.
T req<T>(Object? value, T Function(Object value) decode,
        T Function() fallback) =>
    value == null ? fallback() : decode(value);

/// Decodes an `anyOf` of models without a discriminator: the first member
/// whose distinguishing keys are all present (or, failing that, the first with
/// any of them), otherwise the raw JSON object.
Object decodeUnion(
    Object? value,
    List<
            ({
              Set<String> keys,
              Object Function(Map<String, dynamic> json) decode
            })>
        members) {
  final map = asJsonMap(value);
  for (final member in members) {
    if (member.keys.isNotEmpty && member.keys.every(map.containsKey)) {
      return member.decode(map);
    }
  }
  for (final member in members) {
    if (member.keys.any(map.containsKey)) return member.decode(map);
  }
  return map;
}

/// Decodes a `oneOf` with a discriminator: the matching model when the
/// discriminator value is known, otherwise the raw JSON object.
Object decodeDiscriminated(Object? value, String property,
    Map<String, Object Function(Map<String, dynamic> json)> decoders) {
  final map = asJsonMap(value);
  final decoder = decoders[map[property]];
  return decoder == null ? map : decoder(map);
}

/// Returns the entries of [json] whose keys are not in [known].
Map<String, dynamic> unknownKeys(Map<String, dynamic> json, Set<String> known) {
  if (json.length <= known.length && json.keys.every(known.contains)) {
    return const {};
  }
  return {
    for (final entry in json.entries)
      if (!known.contains(entry.key)) entry.key: entry.value,
  };
}

/// Converts models nested anywhere in [value] to JSON maps.
Object? encodeAny(Object? value) {
  if (value is FreeAstroModel) return value.toJson();
  if (value is List) return [for (final item in value) encodeAny(item)];
  if (value is Map) {
    return {
      for (final entry in value.entries) '${entry.key}': encodeAny(entry.value),
    };
  }
  return value;
}
