import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import '../config/api_keys.dart';

class ChatApiException implements Exception {
  const ChatApiException();
}

class GeminiService {
  static const String _apiKey = geminiApiKey;
  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  static Future<String> getChatResponse(
    List<Map<String, String>> messages, {
    String model = 'gemini-3.5-flash-lite',
  }) async {
    try {
      if (_apiKey.trim().isEmpty) throw const ChatApiException();
      String? systemPrompt;
      final contents = <Map<String, dynamic>>[];

      for (final msg in messages) {
        final role = msg['role'];
        final content = msg['content'] ?? '';

        if (role == 'system') {
          systemPrompt = content;
        } else if (role == 'user') {
          contents.add({
            'role': 'user',
            'parts': [
              {'text': content},
            ],
          });
        } else if (role == 'assistant' || role == 'model') {
          contents.add({
            'role': 'model',
            'parts': [
              {'text': content},
            ],
          });
        }
      }

      final bodyMap = <String, dynamic>{'contents': contents};

      if (systemPrompt != null && systemPrompt.isNotEmpty) {
        bodyMap['system_instruction'] = {
          'parts': [
            {'text': systemPrompt},
          ],
        };
      }

      final url = Uri.parse('$_baseUrl/$model:generateContent');
      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'X-goog-api-key': _apiKey,
            },
            body: jsonEncode(bodyMap),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final candidates = data['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
          if (parts != null && parts.isNotEmpty) {
            final text = parts
                .where((p) => p['text'] != null)
                .map((p) => p['text'].toString())
                .join('');
            if (text.isNotEmpty) return text;
          }
        }
        throw const ChatApiException();
      } else {
        throw const ChatApiException();
      }
    } on ChatApiException {
      rethrow;
    } on TimeoutException {
      throw const ChatApiException();
    } catch (_) {
      throw const ChatApiException();
    }
  }
}
