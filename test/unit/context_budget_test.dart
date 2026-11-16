import 'package:ai_interview/llm/context_budget.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cv = SourceDocument(
    title: 'CV',
    kind: 'cv',
    body:
        'Sam Lee\nBackend engineer\n\n'
        'EXPERIENCE:\nBuilt Kubernetes platform tooling in Go at Acme.\n\n'
        'EDUCATION:\nBSc Computer Science.\n\n'
        'HOBBIES:\nPottery and hiking on weekends.',
  );

  test('everything is kept verbatim when it fits', () {
    final out = const ContextBudget().apply(
      documents: [cv],
      jobDescription: 'Go engineer',
    );
    expect(out.anyExcerpted, isFalse);
    expect(out.documents.single.body, cv.body);
    expect(out.documents.single.excerpted, isFalse);
  });

  test('empty documents are dropped', () {
    final out = const ContextBudget().apply(
      documents: [const SourceDocument(title: 'x', kind: 'cv', body: '  ')],
      jobDescription: '',
    );
    expect(out.documents, isEmpty);
  });

  test('over budget keeps sections matching the job description', () {
    final out = const ContextBudget(
      maxTokens: 34,
      maxJobTokens: 8,
    ).apply(documents: [cv], jobDescription: 'Kubernetes Go platform engineer');
    final body = out.documents.single.body;
    expect(out.documents.single.excerpted, isTrue);
    expect(body, contains('Kubernetes'));
    expect(body, isNot(contains('Pottery')));
    expect(out.estimatedTokens, lessThanOrEqualTo(34));
  });

  test('first CV section (header) is pinned', () {
    final out = const ContextBudget(
      maxTokens: 50,
      maxJobTokens: 10,
    ).apply(documents: [cv], jobDescription: 'Kubernetes Go');
    expect(out.documents.single.body, contains('Sam Lee'));
  });

  test('selection is deterministic (stable prefix)', () {
    String run() =>
        const ContextBudget(maxTokens: 60)
            .apply(documents: [cv], jobDescription: 'Kubernetes Go')
            .documents
            .single
            .body;
    expect(run(), run());
  });

  test('long job description is truncated at a boundary', () {
    final jd = List.filled(200, 'Sentence about the role.').join(' ');
    final out = const ContextBudget(maxJobTokens: 50)
        .apply(documents: const [], jobDescription: jd);
    expect(out.jobTruncated, isTrue);
    expect(out.jobDescription.length, lessThan(300));
    expect(out.jobDescription, endsWith(ContextBudget.excerptGap));
  });

  test('splitSections splits on blank lines and headings', () {
    final s = ContextBudget.splitSections(
      'Intro line here for the candidate.\nSKILLS\nDart, Go, SQL and more\n\n'
      'Other paragraph here.',
    );
    expect(s.length, greaterThanOrEqualTo(2));
  });

  test('gap marker is inserted between non-adjacent sections', () {
    final out = const ContextBudget(
      maxTokens: 40,
      maxJobTokens: 5,
    ).apply(documents: [cv], jobDescription: 'Pottery hiking');
    final body = out.documents.single.body;
    // The tiny header merges into the next section and is pinned with it.
    expect(body, contains('Sam Lee'));
    expect(body, contains('Pottery'));
    expect(body, isNot(contains('BSc')));
    expect(body, contains(ContextBudget.excerptGap));
  });

  test('extractKeywords drops stopwords and short words', () {
    final k = ContextBudget.extractKeywords('The team will use Go and SQL');
    expect(k, contains('sql'));
    expect(k, isNot(contains('the')));
    expect(k, isNot(contains('team')));
  });

  test('estimateTokens is ~4 chars per token', () {
    expect(estimateTokens('a' * 400), 100);
    expect(estimateTokens(''), 0);
  });
}
