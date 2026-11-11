/// A request or response object generated from the FreeAstroAPI OpenAPI
/// document.
///
/// Every model has a `fromJson` factory and a [toJson] method. Fields the API
/// returns that this SDK version does not model yet are kept in
/// [additionalProperties] and written back by [toJson].
abstract interface class FreeAstroModel {
  /// Properties present in the JSON object that have no typed field.
  Map<String, dynamic> get additionalProperties;

  /// Encodes this object as a JSON map.
  Map<String, dynamic> toJson();
}
