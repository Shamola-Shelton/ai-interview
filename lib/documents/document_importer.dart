import 'dart:typed_data';

import 'package:ai_interview/documents/text_extractor.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';

class ImportedText {
  const new({required this.title, required this.format, required this.text});

  final String title;

  /// 'pdf', 'docx' or 'txt'.
  final String format;
  final String text;
}

/// Picks a PDF, DOCX or TXT file and extracts its text on-device.
class DocumentImporter {
  const new();

  /// Returns null if the user cancels.
  Future<ImportedText?> pickAndExtract() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: TextExtractor.supportedExtensions,
    );
    if (file == null) return null;
    final ext = (file.extension ?? '').toLowerCase();
    final bytes = await file.xFile.readAsBytes();
    final title = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    final text = switch (ext) {
      'txt' => TextExtractor.fromTxt(bytes),
      'docx' => TextExtractor.fromDocx(bytes),
      'pdf' => await _pdfText(bytes, file.name),
      _ => throw FormatException('Unsupported file type: .$ext'),
    };
    if (text.trim().isEmpty) {
      throw FormatException(
        ext == 'pdf'
            ? 'No text found. The PDF may be a scanned image; paste the text instead.'
            : 'No text found in the file.',
      );
    }
    return ImportedText(title: title, format: ext, text: text);
  }

  static Future<String> _pdfText(Uint8List bytes, String name) async {
    await pdfrxFlutterInitialize();
    final doc = await PdfDocument.openData(bytes, sourceName: name);
    try {
      final pages = <String>[];
      for (final page in doc.pages) {
        final text = await page.loadText();
        if (text != null) pages.add(text.fullText);
      }
      return TextExtractor.normalize(pages.join('\n\n'));
    } finally {
      await doc.dispose();
    }
  }
}
