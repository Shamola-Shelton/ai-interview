import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_interview/documents/text_extractor.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:ai_interview/transcription/transcript_formatter.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List docx(String documentXml) {
  final archive = Archive()
    ..addFile(ArchiveFile.bytes('word/document.xml', utf8.encode(documentXml)));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('TextExtractor', () {
    test('txt: UTF-8 with BOM and CRLF', () {
      final bytes = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('Line one\r\n\r\n\r\n\r\nLine two'),
      ]);
      expect(TextExtractor.fromTxt(bytes), 'Line one\n\nLine two');
    });

    test('txt: falls back to Latin-1', () {
      expect(
        TextExtractor.fromTxt(Uint8List.fromList([0x63, 0x61, 0x66, 0xE9])),
        'café',
      );
    });

    test('docx: paragraphs, tabs and breaks', () {
      const xml =
          '<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
          '<w:p><w:r><w:t>Sam Lee</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>Engineer</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>2020</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>A</w:t><w:br/><w:t>B</w:t></w:r></w:p>'
          '</w:body></w:document>';
      expect(
        TextExtractor.fromDocx(docx(xml)),
        'Sam Lee\nEngineer\t2020\nA\nB',
      );
    });

    test('docx: invalid files throw FormatException', () {
      expect(
        () => TextExtractor.fromDocx(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      final noDoc = Uint8List.fromList(
        ZipEncoder().encode(
          Archive()..addFile(ArchiveFile.bytes('x.txt', [1])),
        ),
      );
      expect(() => TextExtractor.fromDocx(noDoc), throwsFormatException);
    });
  });

  group('SpeechMetrics', () {
    test('counts words and wpm', () {
      final m = SpeechMetrics.analyze(
        List.filled(120, 'word').join(' '),
        const Duration(seconds: 60),
      );
      expect(m.wordCount, 120);
      expect(m.wordsPerMinute, 120);
    });

    test('wpm is unknown for typed/short answers', () {
      expect(
        SpeechMetrics.analyze('hello there', Duration.zero).wordsPerMinute,
        isNull,
      );
      expect(
        SpeechMetrics.analyze('hi', const Duration(seconds: 1)).wordsPerMinute,
        isNull,
      );
    });

    test('filler words are counted', () {
      final f = SpeechMetrics.countFillers(
        'Um, so I basically, uh, led the team. You know, it was kind of hard, like, really.',
      );
      expect(f['um'], 1);
      expect(f['uh'], 1);
      expect(f['basically'], 1);
      expect(f['you know'], 1);
      expect(f['kind of'], 1);
      expect(f['like'], 1);
    });

    test('legitimate uses are not counted as fillers', () {
      final f = SpeechMetrics.countFillers(
        "I'd like to work on things like databases. You know what I mean? "
        'We shipped a number of features.',
      );
      expect(f.containsKey('like'), isFalse);
      expect(f.containsKey('you know'), isFalse);
      expect(f.containsKey('um'), isFalse);
    });

    test('describe includes the facts the LLM needs', () {
      final text = SpeechMetrics.analyze(
        'Um ${List.filled(30, 'word').join(' ')}',
        const Duration(seconds: 15),
      ).describe();
      expect(text, contains('31 words'));
      expect(text, contains('words/min'));
      expect(text, contains('"um" ×1'));
    });
  });

  group('TranscriptFormatter', () {
    test('turns ALL CAPS model output into a readable sentence', () {
      expect(
        TranscriptFormatter.format('TELL ME ABOUT YOURSELF'),
        'Tell me about yourself',
      );
    });

    test('fixes the pronoun I and contractions', () {
      expect(
        TranscriptFormatter.format("I THINK I'M READY AND I'LL TRY"),
        "I think I'm ready and I'll try",
      );
    });

    test('leaves mixed-case text alone', () {
      expect(
        TranscriptFormatter.format('Already Fine here'),
        'Already Fine here',
      );
    });

    test('collapses whitespace and rejects empty or symbol-only text', () {
      expect(TranscriptFormatter.format('  HELLO    WORLD '), 'Hello world');
      expect(TranscriptFormatter.format('   '), isEmpty);
      expect(TranscriptFormatter.format("' . '"), isEmpty);
    });

    test('asQuestion appends a question mark once', () {
      expect(TranscriptFormatter.asQuestion('Why us'), 'Why us?');
      expect(TranscriptFormatter.asQuestion('Why us.'), 'Why us?');
      expect(TranscriptFormatter.asQuestion('Why us?'), 'Why us?');
      expect(TranscriptFormatter.asQuestion(''), isEmpty);
    });
  });
}
