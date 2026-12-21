import 'gemini_service.dart';

class GroqService {
  static Future<String> getChatResponse(
    List<Map<String, String>> messages, {
    String model = 'gemini-3.5-flash-lite',
  }) async {
    return GeminiService.getChatResponse(messages, model: model);
  }
}
