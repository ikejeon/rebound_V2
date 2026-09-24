import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'models.dart';

class ApiFailure implements Exception {
  final String message;
  const ApiFailure(this.message);
  @override
  String toString() => message;
}

class ReboundApi {
  final String baseUrl;
  final http.Client client;
  String? betaToken;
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

  Future<dynamic> _request(String path, {Json? body, bool ai = false}) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = <String, String>{
        'Accept': 'application/json',
        if (betaToken != null) 'Authorization': 'Bearer $betaToken',
      };
      final response =
          await (body == null
                  ? client.get(uri, headers: headers)
                  : client.post(
                      uri,
                      headers: {...headers, 'Content-Type': 'application/json'},
                      body: jsonEncode(body),
                    ))
              .timeout(Duration(seconds: ai ? 70 : 15));
      if (response.statusCode == 401) {
        throw const ApiFailure('Enter a valid beta access key to continue.');
      }
      if (response.statusCode == 429) {
        throw const ApiFailure(
          'Too many requests. Try again in a minute, or later if the beta AI budget is exhausted. Basic findings remain available.',
        );
      }
      if (response.statusCode >= 500) {
        throw const ApiFailure(
          'The assessment service is unavailable. Your saved results remain on this device.',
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
        'The request timed out. Check your connection and retry.',
      );
    } on Exception {
      throw const ApiFailure(
        'Could not reach Rebound. Check your connection. Saved results are available offline.',
      );
    }
  }

  Future<List<Json>> catalog() async =>
      List<Json>.from(await _request('/products'));
  Future<List<Json>> lookup(String barcode) async {
    final data = await _request(
      '/products/lookup?barcode=${Uri.encodeQueryComponent(barcode)}&market=US',
    );
    return List<Json>.from(data['candidates']);
  }

  Future<Json> resolve(Json draft) async =>
      Json.from(await _request('/formulas/resolve', body: draft));
  Future<Json> identify(Json draft) async =>
      Json.from(await _request('/formulas/identify', body: draft, ai: true));
  Future<AssessmentResult> assess(Json draft, SkinProfile profile) async =>
      AssessmentResult(
        Json.from(
          await _request(
            '/assessments',
            body: {
              'formula': draft,
              'profile': profile.toApi(),
              'goals': profile.goals,
            },
          ),
        ),
      );
  Future<Json> explain(
    Json draft,
    SkinProfile profile, {
    String? revision,
  }) async {
    final body = <String, dynamic>{
      'assessment': {
        'formula': draft,
        'profile': profile.toApi(),
        'goals': profile.goals,
      },
    };
    if (revision != null) body['knowledgeRevision'] = revision;
    return Json.from(
      await _request('/assessments/explanation', ai: true, body: body),
    );
  }

  Future<Json> evidence(String id) async =>
      Json.from(await _request('/evidence/${Uri.encodeComponent(id)}'));
  void close() => client.close();
}
