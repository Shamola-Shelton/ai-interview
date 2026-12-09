import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/live_session/live_session_screen.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:ai_interview/session/turn_assigner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';

class FakeActions implements SessionActions {
  final calls = <String>[];

  @override
  Future<void> submitTypedQuestion(String text) async =>
      calls.add('question:$text');
  @override
  Future<void> treatAsQuestion([String? text]) async =>
      calls.add('treat:${text ?? ''}');
  @override
  void toggleModelAnswer() => calls.add('toggle');
  @override
  Future<void> refineModelAnswer(AnswerRefinement refinement) async =>
      calls.add('refine:${refinement.name}');
  @override
  Future<void> saveModelAnswer() async => calls.add('save');
  @override
  void setResponseStyle(ResponseStyle style) =>
      calls.add('style:${style.name}');
  @override
  Future<void> finishAnswer() async => calls.add('done');
  @override
  Future<void> submitTypedAnswer(String text) async =>
      calls.add('answer:$text');
  @override
  Future<void> correctAnswer(String text) async => calls.add('correct:$text');
  @override
  Future<void> retry() async => calls.add('retry');
  @override
  Future<void> retryLlm() async => calls.add('retryLlm');
  @override
  Future<void> nextQuestion() async => calls.add('next');
  @override
  Future<void> finishSessionReview() async => calls.add('reviewSession');
  @override
  Future<void> restartListening() async => calls.add('restartMic');
  @override
  void dismissNotice() => calls.add('dismiss');
  @override
  Future<void> end() async => calls.add('end');
  @override
  void setForeground({required bool foreground}) =>
      calls.add('foreground:$foreground');
  @override
  Future<void> paywallClosed({required bool premium}) async =>
      calls.add('paywallClosed:$premium');
}

SessionViewState base({
  PracticeMode mode = PracticeMode.coach,
  InputKind input = InputKind.mic,
}) => SessionViewState(mode: mode, input: input, questionCap: 5);

Future<FakeActions> pump(WidgetTester tester, SessionViewState state) async {
  final actions = FakeActions();
  tester.view.physicalSize = const Size(800, 1800);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: LiveSessionView(state: state, actions: actions),
    ),
  );
  return actions;
}

/// A session view with the paywall's dependencies faked.
Future<FakeActions> pumpScoped(
  WidgetTester tester,
  SessionViewState state, {
  FakeActions? actions,
  FakeBilling? billing,
}) async {
  final fake = actions ?? FakeActions();
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        billingServiceProvider.overrideWithValue(
          billing ?? FakeBilling(plans: [yearlyPlan(), monthlyPlan()]),
        ),
        entitlementProvider.overrideWith(FixedEntitlement.new),
      ],
      child: MaterialApp(
        home: LiveSessionView(state: state, actions: fake),
      ),
    ),
  );
  return fake;
}

String status(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('statusLabel'))).data!;

void main() {
  testWidgets('always shows the rehearsal-only label', (tester) async {
    for (final phase in SessionPhase.values) {
      await pump(tester, base().copyWith(phase: phase));
      expect(find.text(RehearsalBanner.text), findsOneWidget, reason: '$phase');
    }
  });

  group('free practice time', () {
    testWidgets('shows the time left while it counts down', (tester) async {
      await pump(tester, base().copyWith(freeSecondsLeft: 245));
      expect(find.byKey(const Key('freeTime')), findsOneWidget);
      expect(find.textContaining('4:05'), findsOneWidget);
    });

    testWidgets('is hidden for premium users and while unknown', (tester) async {
      await pump(tester, base());
      expect(find.byKey(const Key('freeTime')), findsNothing);
      await pump(tester, base().copyWith(freeSecondsLeft: 100, premium: true));
      expect(find.byKey(const Key('freeTime')), findsNothing);
    });

    testWidgets('reports the app leaving and returning to the foreground', (
      tester,
    ) async {
      final actions = await pump(tester, base());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(
        actions.calls.where((c) => c.startsWith('foreground:')),
        ['foreground:false', 'foreground:true'],
      );
    });

    testWidgets('opens the paywall when the time runs out', (tester) async {
      final actions = await pumpScoped(tester, base().copyWith(freeSecondsLeft: 5));
      expect(find.text('Practise without limits'), findsNothing);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            billingServiceProvider.overrideWithValue(
              FakeBilling(plans: [yearlyPlan(), monthlyPlan()]),
            ),
            entitlementProvider.overrideWith(FixedEntitlement.new),
          ],
          child: MaterialApp(
            home: LiveSessionView(
              state: base().copyWith(freeSecondsLeft: 0, paywall: true),
              actions: actions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Practise without limits'), findsOneWidget);
      expect(find.textContaining("used today's free practice time"), findsOneWidget);
    });

    testWidgets('closing the paywall without subscribing ends the session', (
      tester,
    ) async {
      final actions = await pumpScoped(
        tester,
        base().copyWith(freeSecondsLeft: 0, paywall: true),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('notNow')));
      await tester.pumpAndSettle();
      expect(actions.calls, containsAllInOrder(['paywallClosed:false', 'end']));
    });
  });

  testWidgets('a misheard answer can be edited and coached again', (
    tester,
  ) async {
    final actions = await pump(
      tester,
      base().copyWith(
        phase: SessionPhase.review,
        question: 'Why us?',
        answerText: 'I like the Mitchell.',
        output: 'Score: 5/10 ok',
      ),
    );
    await tester.tap(find.byKey(const Key('editAnswer')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('editAnswerField')),
      'I like the mission.',
    );
    await tester.tap(find.byKey(const Key('saveAnswerEdit')));
    await tester.pumpAndSettle();
    expect(actions.calls, contains('correct:I like the mission.'));
  });

  group('status indicator', () {
    final expected = <SessionPhase, String>{
      SessionPhase.preparing: 'Preparing',
      SessionPhase.listening: 'Listening for a question',
      SessionPhase.userTurn: 'Your turn',
      SessionPhase.finishing: 'Finishing transcript',
      SessionPhase.generatingFeedback: 'Reading your answer',
      SessionPhase.review: 'Review',
      SessionPhase.ended: 'Session ended',
    };
    expected.forEach((phase, label) {
      testWidgets('$phase -> $label', (tester) async {
        await pump(tester, base().copyWith(phase: phase, question: 'Why?'));
        expect(status(tester), label);
      });
    });

    testWidgets('detected question while generating (mode 2)', (tester) async {
      await pump(
        tester,
        base(mode: PracticeMode.model).copyWith(
          phase: SessionPhase.generatingModelAnswer,
          question: 'Why us?',
        ),
      );
      expect(status(tester), contains('Question detected'));
    });

    testWidgets('thinking turns into writing once words arrive', (
      tester,
    ) async {
      await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.generatingFeedback,
          question: 'Why?',
          output: 'Score: 7',
        ),
      );
      expect(status(tester), 'Writing feedback');
      await pump(
        tester,
        base(mode: PracticeMode.model).copyWith(
          phase: SessionPhase.generatingModelAnswer,
          question: 'Why?',
          modelAnswer: 'I',
        ),
      );
      expect(status(tester), 'Writing the model answer');
    });

    testWidgets('says what to do next', (tester) async {
      await pump(
        tester,
        base().copyWith(phase: SessionPhase.userTurn, question: 'Why?'),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('statusHint'))).data,
        contains("I'm done"),
      );
    });

    testWidgets('no pulsing when the system asks for less motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: Scaffold(
              body: StatusBar(
                state: base().copyWith(phase: SessionPhase.userTurn),
              ),
            ),
          ),
        ),
      );
      // pumpAndSettle would time out on a repeating animation.
      await tester.pumpAndSettle();
      expect(find.text('Your turn'), findsOneWidget);
    });

    testWidgets('typed input says waiting, not listening', (tester) async {
      await pump(
        tester,
        base(input: InputKind.typed).copyWith(phase: SessionPhase.listening),
      );
      expect(status(tester), 'Waiting for a question');
    });

    testWidgets('shows download progress while preparing', (tester) async {
      await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.preparing,
          status: 'Downloading speech model base.en (141 MB): 42%',
        ),
      );
      expect(find.textContaining('42%'), findsOneWidget);
    });
  });

  testWidgets('shows question cap and LLM call usage', (tester) async {
    await pump(
      tester,
      base().copyWith(
        phase: SessionPhase.listening,
        questionsAsked: 2,
        llmCalls: 3,
      ),
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('usage'))).data,
      'Q 2/5 · LLM calls 3',
    );
  });

  group('listening', () {
    testWidgets('treat-as-question button and typed question work', (
      tester,
    ) async {
      final actions = await pump(
        tester,
        base().copyWith(phase: SessionPhase.listening),
      );
      await tester.tap(find.byKey(const Key('treatAsQuestion')));
      await tester.enterText(find.byKey(const Key('questionField')), 'Why us?');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(actions.calls, ['treat:', 'question:Why us?']);
    });

    testWidgets('typed mode has no treat-as-question button', (tester) async {
      await pump(
        tester,
        base(input: InputKind.typed).copyWith(phase: SessionPhase.listening),
      );
      expect(find.byKey(const Key('treatAsQuestion')), findsNothing);
      expect(find.byKey(const Key('questionField')), findsOneWidget);
    });

    testWidgets('transcript lines offer "treat this as a question"', (
      tester,
    ) async {
      final actions = await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.listening,
          lines: const [
            TranscriptLine(
              Speaker.interviewer,
              'Your experience with Go',
              Duration.zero,
            ),
          ],
        ),
      );
      expect(find.text('Your experience with Go'), findsOneWidget);
      await tester.tap(find.byTooltip('Treat this as a question'));
      expect(actions.calls, ['treat:Your experience with Go']);
    });

    testWidgets('cap reached hides question entry', (tester) async {
      await pump(
        tester,
        base().copyWith(phase: SessionPhase.listening, questionsAsked: 5),
      );
      expect(find.byKey(const Key('questionField')), findsNothing);
      expect(find.byKey(const Key('treatAsQuestion')), findsNothing);
    });
  });

  group('mode 1', () {
    testWidgets('your turn (mic): cue, live transcript, done button', (
      tester,
    ) async {
      final actions = await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.userTurn,
          question: 'Tell me about yourself.',
          answerText: 'I am an engineer',
          turnElapsed: const Duration(seconds: 65),
        ),
      );
      expect(find.byKey(const Key('yourTurnCard')), findsOneWidget);
      expect(find.text('Tell me about yourself.'), findsOneWidget);
      expect(find.text('I am an engineer'), findsOneWidget);
      expect(find.text('1:05'), findsOneWidget);
      await tester.tap(find.byKey(const Key('doneButton')));
      expect(actions.calls, ['done']);
    });

    testWidgets('your turn (typed): answer field submits', (tester) async {
      final actions = await pump(
        tester,
        base(input: InputKind.typed)
            .copyWith(phase: SessionPhase.userTurn, question: 'Why us?'),
      );
      await tester.enterText(find.byKey(const Key('answerField')), 'Mission.');
      await tester.tap(find.text('Submit answer'));
      expect(actions.calls, ['answer:Mission.']);
    });

    testWidgets('feedback streams in and review actions appear', (
      tester,
    ) async {
      final metrics = SpeechMetrics.analyze(
        'um hello there',
        const Duration(seconds: 10),
      );
      final actions = await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.review,
          question: 'Why us?',
          answerText: 'um hello there',
          output: 'Score: 6/10',
          attempts: [AttemptSummary(1, metrics), AttemptSummary(2, metrics)],
          attemptNo: 2,
        ),
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('outputCard')),
          matching: find.text('Feedback'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scoreBadge')), findsOneWidget);
      expect(find.text('6 / 10'), findsOneWidget);
      expect(find.text('Attempts'), findsOneWidget);
      expect(find.textContaining('Question · attempt 2'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('retryButton')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('retryButton')));
      await tester.ensureVisible(find.byKey(const Key('nextButton')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('nextButton')));
      expect(actions.calls, ['retry', 'next']);
    });

    testWidgets('generating shows a placeholder before the first token', (
      tester,
    ) async {
      await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.generatingFeedback,
          question: 'Why?',
          answerText: 'a b',
        ),
      );
      expect(find.byKey(const Key('outputCard')), findsOneWidget);
      expect(find.text('…'), findsOneWidget);
    });
  });

  group('mode 2', () {
    final model = base(mode: PracticeMode.model);

    testWidgets(
      'question -> model answer with Next question button and no Your delivery',
      (tester) async {
        final actions = await pump(
          tester,
          model.copyWith(
            phase: SessionPhase.modelAnswerReady,
            question: 'Why us?',
            modelAnswer: 'I admire your mission.',
            modelAnswerVisible: true,
          ),
        );
        expect(find.byKey(const Key('questionCard')), findsOneWidget);
        expect(find.byKey(const Key('modelAnswerText')), findsOneWidget);
        expect(find.text('I admire your mission.'), findsOneWidget);
        expect(find.text('Your delivery'), findsNothing);
        expect(find.byKey(const Key('yourTurnCard')), findsNothing);
        expect(find.byKey(const Key('nextButton')), findsOneWidget);

        await tester.tap(find.byKey(const Key('nextButton')));
        expect(actions.calls, ['next']);
      },
    );

    testWidgets(
      'user can set response style (brief, long paragraphs, short, bullets, etc.)',
      (tester) async {
        final actions = await pump(
          tester,
          model.copyWith(
            phase: SessionPhase.modelAnswerReady,
            question: 'Why us?',
            modelAnswer: 'I admire your mission.',
            modelAnswerVisible: true,
          ),
        );
        expect(find.byKey(const Key('responseStyleBar')), findsOneWidget);
        await tester.tap(find.byKey(const Key('style_brief')));
        await tester.tap(find.byKey(const Key('style_longParagraphs')));
        await tester.ensureVisible(find.byKey(const Key('style_bullets')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('style_bullets')));
        expect(actions.calls, [
          'style:brief',
          'style:longParagraphs',
          'style:bullets',
        ]);
      },
    );

    testWidgets('the model answer can be hidden', (tester) async {
      final actions = await pump(
        tester,
        model.copyWith(
          phase: SessionPhase.modelAnswerReady,
          question: 'Why us?',
          modelAnswer: 'SECRET MODEL TEXT',
          modelAnswerVisible: false,
        ),
      );
      expect(find.text('SECRET MODEL TEXT'), findsNothing);
      await tester.tap(find.text('Show'));
      expect(actions.calls, ['toggle']);
    });

    testWidgets('generating shows the streaming model answer', (tester) async {
      await pump(
        tester,
        model.copyWith(
          phase: SessionPhase.generatingModelAnswer,
          question: 'Why us?',
          modelAnswer: 'I admire',
          modelAnswerVisible: true,
        ),
      );
      expect(find.text('I admire'), findsOneWidget);
      expect(find.text('Hide'), findsNothing);
    });

    testWidgets('review comes at the end of session with all Q&As', (
      tester,
    ) async {
      await pump(
        tester,
        model.copyWith(
          phase: SessionPhase.review,
          reviewItems: const [
            QuestionReviewItem(
              question: 'Why us?',
              modelAnswer: 'I admire your mission.',
            ),
            QuestionReviewItem(
              question: 'Tell me about a project.',
              modelAnswer: 'I led the Postgres migration.',
            ),
          ],
        ),
      );
      expect(find.byKey(const Key('sessionReviewSection')), findsOneWidget);
      expect(find.text('Session review (2 questions)'), findsOneWidget);
      expect(find.text('Why us?'), findsOneWidget);
      expect(find.text('I admire your mission.'), findsOneWidget);
      expect(find.text('Tell me about a project.'), findsOneWidget);
      expect(find.text('I led the Postgres migration.'), findsOneWidget);
      expect(find.text('Your delivery'), findsNothing);
    });

    testWidgets(
      'full screen mode shows only listening/model answer and next question',
      (tester) async {
        final actions = await pump(
          tester,
          model.copyWith(
            phase: SessionPhase.modelAnswerReady,
            question: 'Why us?',
            modelAnswer: 'Full screen model answer.',
            modelAnswerVisible: true,
          ),
        );
        expect(find.byKey(const Key('fullScreenButton')), findsOneWidget);
        await tester.tap(find.byKey(const Key('fullScreenButton')));
        await tester.pump();

        expect(find.byKey(const Key('fullScreenView')), findsOneWidget);
        expect(find.byKey(const Key('modelAnswerText')), findsOneWidget);
        expect(find.text('Full screen model answer.'), findsOneWidget);
        expect(find.byKey(const Key('nextButton')), findsOneWidget);
        expect(find.byKey(const Key('responseStyleBar')), findsNothing);
        expect(find.byType(FlowSteps), findsNothing);
        expect(find.byKey(const Key('questionField')), findsNothing);

        await tester.tap(find.byKey(const Key('nextButton')));
        expect(actions.calls, ['next']);

        await tester.tap(find.byKey(const Key('exitFullScreenButton')));
        await tester.pump();
        expect(find.byKey(const Key('fullScreenView')), findsNothing);
        expect(find.byKey(const Key('responseStyleBar')), findsOneWidget);
      },
    );
  });

  group('live words', () {
    testWidgets('shows what is being heard while listening', (tester) async {
      await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.listening,
          livePartial: 'Tell me about',
        ),
      );
      expect(find.byKey(const Key('hearingCard')), findsOneWidget);
      expect(find.text('Tell me about'), findsOneWidget);
    });

    testWidgets('no hearing card when nothing is heard', (tester) async {
      await pump(tester, base().copyWith(phase: SessionPhase.listening));
      expect(find.byKey(const Key('hearingCard')), findsNothing);
    });
  });

  group('flow steps', () {
    test('mode 1 maps phases to question / answer / feedback', () {
      SessionViewState at(SessionPhase p) => base().copyWith(phase: p);
      expect(FlowSteps.stepsFor(PracticeMode.coach), [
        'Question',
        'Your answer',
        'Feedback',
      ]);
      expect(FlowSteps.indexOf(at(SessionPhase.listening)), 0);
      expect(FlowSteps.indexOf(at(SessionPhase.userTurn)), 1);
      expect(FlowSteps.indexOf(at(SessionPhase.generatingFeedback)), 2);
      expect(FlowSteps.indexOf(at(SessionPhase.review)), 2);
    });

    test(
      'mode 2 maps phases to question / model answer / review (no delivery)',
      () {
        SessionViewState at(SessionPhase p) =>
            base(mode: PracticeMode.model).copyWith(phase: p);
        expect(FlowSteps.stepsFor(PracticeMode.model), [
          'Question',
          'Model answer',
          'Review',
        ]);
        expect(FlowSteps.indexOf(at(SessionPhase.listening)), 0);
        expect(FlowSteps.indexOf(at(SessionPhase.generatingModelAnswer)), 1);
        expect(FlowSteps.indexOf(at(SessionPhase.modelAnswerReady)), 1);
        expect(FlowSteps.indexOf(at(SessionPhase.review)), 2);
      },
    );

    testWidgets('renders the steps for the mode', (tester) async {
      await pump(
        tester,
        base(mode: PracticeMode.model)
            .copyWith(phase: SessionPhase.modelAnswerReady),
      );
      final steps = find.byType(FlowSteps);
      expect(
        find.descendant(of: steps, matching: find.text('Your delivery')),
        findsNothing,
      );
      expect(
        find.descendant(of: steps, matching: find.text('Model answer')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: steps, matching: find.text('Review')),
        findsOneWidget,
      );
    });
  });

  group('errors and notices', () {
    testWidgets('error with try again', (tester) async {
      final actions = await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.review,
          question: 'Why?',
          error: 'Rate limit reached on the free tier.',
          canRetryLlm: true,
        ),
      );
      expect(find.byKey(const Key('error')), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(actions.calls, ['retryLlm']);
    });

    testWidgets('notice can be dismissed', (tester) async {
      final actions = await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.listening,
          notice: 'Using fallback model.',
        ),
      );
      expect(find.text('Using fallback model.'), findsOneWidget);
      await tester.tap(find.byTooltip('Dismiss'));
      expect(actions.calls, ['dismiss']);
    });

    testWidgets('audio unavailable explains the typed fallback', (
      tester,
    ) async {
      await pump(
        tester,
        base().copyWith(
          phase: SessionPhase.listening,
          audioUnavailable: 'On-device transcription is not available.',
        ),
      );
      expect(find.textContaining('not available'), findsOneWidget);
      expect(find.byKey(const Key('treatAsQuestion')), findsNothing);
      expect(find.byKey(const Key('questionField')), findsOneWidget);
    });
  });
}
