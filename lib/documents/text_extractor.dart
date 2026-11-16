import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// On-device plain-text extraction. Nothing is uploaded.
abstract final class TextExtractor {
  static const supportedExtensions = ['pdf', 'docx', 'txt'];

  /// Decodes UTF-8 (with or without BOM), falling back to Latin-1.
  static String fromTxt(Uint8List bytes) {
    var data = bytes;
    if (data.length >= 3 &&
        data[0] == 0xEF &&
        data[1] == 0xBB &&
        data[2] == 0xBF) {
      data = data.sublist(3);
    }
    try {
      return normalize(utf8.decode(data));
    } on FormatException {
      return normalize(latin1.decode(data));
    }
  }

  /// Reads `word/document.xml` from a DOCX and keeps paragraph, tab and
  /// line-break structure.
  static String fromDocx(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const FormatException('Not a valid DOCX file.');
    }
    final entry = archive.findFile('word/document.xml');
    if (entry == null) {
      throw const FormatException('DOCX has no word/document.xml.');
    }
    final xml = XmlDocument.parse(utf8.decode(entry.content));
    final out = StringBuffer();
    for (final p in xml.findAllElements('w:p')) {
      final line = StringBuffer();
      for (final node in p.descendants.whereType<XmlElement>()) {
        switch (node.name.qualified) {
          case 'w:t':
            line.write(node.innerText);
          case 'w:tab':
            line.write('\t');
          case 'w:br' || 'w:cr':
            line.write('\n');
        }
      }
      out.writeln(line);
    }
    return normalize(out.toString());
  }

  /// Collapses runs of spaces and more than one blank line.
  static String normalize(String text) => text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(' ', ' ')
      .replaceAll(RegExp('[ \t]+\n'), '\n')
      .replaceAll(RegExp(' {2,}'), ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
