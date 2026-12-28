import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'models.dart';

class ApiFailure implements Exception {
  final String message;

  /// The beta access key is missing, malformed or revoked.
  final bool unauthorized;
  const ApiFailure(this.message, {this.unauthorized = false});
  @override
  String toString() => message;
}

class ReboundApi {
  final String baseUrl;
  final http.Client client;
  String? betaToken;

  /// Whether the service refuses the [betaToken], so that it needs another one.
  final keyRefused = ValueNotifier(false);
  ReboundApi({String? baseUrl, http.Client? client, this.betaToken})
    : baseUrl = baseUrl ?? _configuredUrl(),
      client = client ?? http.Client();
  static String _configuredUrl() {
    const configured = String.fromEnvironment('API_BASE_URL');
    if (configured.isNotEmpty) {
      final uri = Uri.tryParse(configured);
      if (uri == null ||
          uri.host.isEmpty ||
          !['http', 'https'].contains(uri.scheme) ||
          (!kDebugMode && uri.scheme != 'https')) {
        throw const ApiFailure(
          'Use a valid HTTPS API_BASE_URL for release builds.',
        );
      }
      return configured.replaceFirst(RegExp(r'/$'), '');
    }
    if (!kDebugMode) {
      throw const ApiFailure('This build needs its HTTPS service address.');
    }
    return Platform.isAndroid
        ? 'http://10.0.2.2:8087/api/v1'
        : 'http://127.0.0.1:8087/api/v1';
  }

  /// Sends [body], a JSON object or a [photo], or asks for something without one.
  Future<dynamic> _request(
    String path, {
    Json? body,
    Uint8List? photo,
    int seconds = 15,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final token = betaToken;
      final headers = <String, String>{
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };
      final response =
          await (body == null && photo == null
                  ? client.get(uri, headers: headers)
                  : client.post(
                      uri,
                      headers: {
                        ...headers,
                        'Content-Type': photo == null
                            ? 'application/json'
                            : 'image/jpeg',
                      },
                      body: photo ?? jsonEncode(body),
                    ))
              .timeout(Duration(seconds: seconds));
      final refused = response.statusCode == 401;
      if (token == betaToken && (refused || response.statusCode < 400)) {
        keyRefused.value = refused;
      }
      if (refused) {
        throw const ApiFailure(
          'Your invitation key isn\'t active. Enter another one on the first screen, or ask for a new one.',
          unauthorized: true,
        );
      }
      if (response.statusCode == 429) {
        throw const ApiFailure(
          'Rebound is busy. Try again in a minute. If this keeps happening, explanations have reached today\'s limit, and label checks still work.',
        );
      }
      if (response.statusCode >= 500) {
        throw const ApiFailure(
          'Rebound isn\'t available right now. Your saved products are still on this phone.',
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode >= 400) {
        throw ApiFailure(
          decoded is Map
              ? decoded['message'] as String? ?? 'Please check your input.'
              : 'Please check your input.',
        );
      }
      return decoded;
    } on ApiFailure {
      rethrow;
    } on TimeoutException {
      throw const ApiFailure(
        'That took too long. Check your connection and try again.',
      );
    } on Exception {
      throw const ApiFailure(
        'Rebound couldn\'t be reached. Check your connection. Saved products still open offline.',
      );
    }
  }

  Future<List<Json>> catalog() async =>
      List<Json>.from(await _request('/products'));

  /// Ingredient names that match what the user has typed so far.
  Future<List<String>> suggestIngredients(String typed) async =>
      List<String>.from(
        await _request('/ingredients?query=${Uri.encodeQueryComponent(typed)}'),
      );
  Future<List<Json>> lookup(String barcode) async {
    final data = await _request(
      '/products/lookup?barcode=${Uri.encodeQueryComponent(barcode)}&market=US',
    );
    return List<Json>.from(data['candidates']);
  }

  /// Whether the service can have a photo read by AI.
  Future<bool> readsPhotos() async => switch (await _request('/labels/read')) {
    {'available': true} => true,
    _ => false,
  };

  /// Has AI copy the ingredient list in [photo], a JPEG. Without an answer in
  /// time, the phone reads it instead.
  Future<Json> readPhoto(Uint8List photo) async =>
      Json.from(await _request('/labels/read', photo: photo, seconds: 45));

  Future<Json> resolve(Json draft) async =>
      Json.from(await _request('/formulas/resolve', body: draft));
  Future<AssessmentResult> assess(Json draft, SkinProfile profile) async =>
      AssessmentResult({
        ...await _request('/assessments', body: _assessment(draft, profile))
            as Map,
        'checkedFor': profile.avoidIngredients,
      });
  Future<Json> explain(Json draft, SkinProfile profile) async => Json.from(
    await _request(
      '/assessments/explanation',
      seconds: 70,
      body: {'assessment': _assessment(draft, profile)},
    ),
  );
  static Json _assessment(Json draft, SkinProfile profile) => {
    'formula': draft,
    'profile': profile.toApi(),
    'goals': profile.goals,
  };

  Future<Json> evidence(String id) async =>
      Json.from(await _request('/evidence/${Uri.encodeComponent(id)}'));
  void close() => client.close();
}
