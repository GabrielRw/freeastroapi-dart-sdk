/// Official Dart and Flutter client for FreeAstroAPI.
///
/// ```dart
/// import 'package:freeastroapi/freeastroapi.dart';
///
/// final client = FreeAstro(apiKey: 'YOUR_API_KEY');
/// final cities = await client.geo.search(q: 'Paris', limit: 3);
/// ```
///
/// Never ship an API key inside a mobile or web app. Call FreeAstroAPI from
/// your backend or through a proxy that adds the key.
library;

export 'src/client.dart';
export 'src/content.dart';
export 'src/exceptions.dart' hide exceptionFromResponse, parseRetryAfter;
export 'src/generated/models.dart';
export 'src/generated/operations.dart';
export 'src/model.dart';
