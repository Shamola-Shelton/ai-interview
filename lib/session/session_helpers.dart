import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/turn_assigner.dart';

/// The last two things the interviewer said, joined, or null when they have
/// said nothing yet. Sent with a question so a follow-up makes sense.
String? recentInterviewerContext(List<TranscriptLine> lines) {
  final interviewerLines = lines
      .where((l) => l.speaker == Speaker.interviewer)
      .toList();
  if (interviewerLines.isEmpty) return null;
  final recent = interviewerLines.length <= 2
      ? interviewerLines
      : interviewerLines.sublist(interviewerLines.length - 2);
  return recent.map((l) => l.text.trim()).where((t) => t.isNotEmpty).join(' ');
}

/// The question as the model understood it, or null when it is the same as
/// the one asked (ignoring case and punctuation).
String? heardIfDifferent(String? heard, String question) {
  if (heard == null) return null;
  String norm(String s) =>
      s.toLowerCase().replaceAll(RegExp('[^a-z0-9 ]'), '').trim();
  return norm(heard) == norm(question) ? null : heard;
}

/// [items] with [item] added. A later attempt at the same question (a retry
/// or a refinement) replaces the previous entry instead of adding a second.
List<QuestionReviewItem> withReviewItem(
  List<QuestionReviewItem> items,
  QuestionReviewItem item, {
  required int attemptNo,
}) {
  final updated = [...items];
  if (attemptNo > 1 &&
      updated.isNotEmpty &&
      updated.last.question == item.question) {
    updated[updated.length - 1] = item;
  } else {
    updated.add(item);
  }
  return updated;
}
