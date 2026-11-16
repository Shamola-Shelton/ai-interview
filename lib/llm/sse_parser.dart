import 'dart:convert';

/// One parsed chunk of an OpenAI-compatible streaming response.
class ChatDelta {
  const new({this.content = '', this.finishReason, this.done = false});

  final String content;
  final String? finishReason;

  /// True for the terminal `data: [DONE]` line.
  final bool done;
}

/// Converts a stream of raw SSE text into [ChatDelta]s.
///
/// Handles events split across network chunks, CRLF line endings, comment
/// lines, and ignores non-content fields such as `reasoning`.
Stream<ChatDelta> parseChatSse(Stream<String> text) async* {
  final buffer = StringBuffer();
  await for (final chunk in text) {
    buffer.write(chunk);
    var data = buffer.toString();
    int newline;
    while ((newline = data.indexOf('\n')) != -1) {
      final line = data.substring(0, newline).trimRight();
      data = data.substring(newline + 1);
      final delta = _parseLine(line);
      if (delta != null) yield delta;
      if (delta?.done ?? false) return;
    }
    buffer
      ..clear()
      ..write(data);
  }
  final tail = _parseLine(buffer.toString().trim());
  if (tail != null) yield tail;
}

ChatDelta? _parseLine(String line) {
  if (!line.startsWith('data:')) return null;
  final payload = line.substring(5).trim();
  if (payload.isEmpty) return null;
  if (payload == '[DONE]') return const ChatDelta(done: true);
  final Object? json;
  try {
    json = jsonDecode(payload);
  } on FormatException {
    return null;
  }
  if (json is! Map<String, dynamic>) return null;
  final error = json['error'];
  if (error is Map<String, dynamic>) {
    throw SseErrorEvent(error['message']?.toString() ?? 'Unknown error');
  }
  final choices = json['choices'];
  if (choices is! List || choices.isEmpty) return null;
  final choice = choices.first;
  if (choice is! Map<String, dynamic>) return null;
  final delta = choice['delta'];
  final content = delta is Map<String, dynamic> ? delta['content'] : null;
  return ChatDelta(
    content: content is String ? content : '',
    finishReason: choice['finish_reason'] as String?,
  );
}

/// An error object delivered inside the event stream.
class SseErrorEvent implements Exception {
  const new(this.message);
  final String message;
}
