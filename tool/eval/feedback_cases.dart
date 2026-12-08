// Sample answers of known quality for evaluating the Mode 1 coach. Pure Dart.
// Each answer is said by one of the candidates in dataset.dart, so the coach
// has a real CV to compare against. The answers are invented.
import 'package:ai_interview/eval/feedback_scorer.dart';

class FeedbackCase {
  const FeedbackCase({
    required this.id,
    required this.candidateId,
    required this.question,
    required this.answer,
    required this.quality,
  });

  final String id;
  final String candidateId;
  final String question;
  final String answer;
  final AnswerQuality quality;
}

const feedbackCases = [
  FeedbackCase(
    id: 'jordan-strong-migration',
    candidateId: 'jordan',
    question: 'Describe a project you are most proud of.',
    quality: AnswerQuality.strong,
    answer:
        'The project I am proudest of is moving our ledger service from MySQL '
        'to PostgreSQL at Northwind Payments. The old database was the '
        'bottleneck: p99 latency was 480 milliseconds and payouts were '
        'slowing down. I planned the move in three stages, ran both '
        'databases in parallel, and checked every write against both before '
        'switching. We cut over with zero downtime, and p99 latency dropped '
        'to 120 milliseconds. What I am proud of is that nobody outside the '
        'team noticed the switch.',
  ),
  FeedbackCase(
    id: 'jordan-weak-vague',
    candidateId: 'jordan',
    question: 'Describe a project you are most proud of.',
    quality: AnswerQuality.weak,
    answer:
        'Um, well, I have worked on a lot of projects, and, um, I guess they '
        'were all pretty good. I like working with the team and, you know, '
        'making things better. There was a database thing once and it went '
        'okay I think. Yeah, I am proud of most of my work really.',
  ),
  FeedbackCase(
    id: 'jordan-strong-oncall',
    candidateId: 'jordan',
    question: 'Tell me about a time you improved a process.',
    quality: AnswerQuality.strong,
    answer:
        'Our on-call rotation of six engineers was getting too many pages, '
        'and people were burning out. I looked at three months of pages and '
        'found most came from noisy alerts. I rewrote the alerting rules in '
        'Grafana so only customer-facing problems paged someone. Pages '
        'dropped by 35 percent, and the team told me the nights were '
        'finally quiet.',
  ),
  FeedbackCase(
    id: 'jordan-weak-offtopic',
    candidateId: 'jordan',
    question: 'Tell me about a time you improved a process.',
    quality: AnswerQuality.weak,
    answer:
        'I think process is important. My favourite thing is probably '
        'coffee in the morning and then looking at what the day holds. '
        'Basically I am a very hard worker and a team player and I always '
        'give a hundred percent.',
  ),
  FeedbackCase(
    id: 'priya-strong-launch',
    candidateId: 'priya',
    question: 'Tell me about a time you exceeded expectations.',
    quality: AnswerQuality.strong,
    answer:
        'At Cobalt CRM I ran the launch of Cobalt Insights. Before writing '
        'any messaging I interviewed 45 customers to understand who the '
        'buyer really was, and I built our first personas from that. We '
        'launched with a message built on what those customers told me, and '
        'we reached 1,200 paying teams in six months, well above the plan.',
  ),
  FeedbackCase(
    id: 'priya-weak-fillers',
    candidateId: 'priya',
    question: 'Tell me about a time you exceeded expectations.',
    quality: AnswerQuality.weak,
    answer:
        'So, um, I guess, like, I did a launch once, and, um, it was kind '
        'of successful. Like, people liked it, I think. And, you know, I '
        'was, um, really involved. So yeah. It was, like, a good thing for '
        'the company I guess.',
  ),
  FeedbackCase(
    id: 'priya-strong-pricing',
    candidateId: 'priya',
    question: 'Describe a time you used data to make a decision.',
    quality: AnswerQuality.strong,
    answer:
        'Our trial-to-paid conversion was stuck at 9 percent, and I '
        'suspected the pricing page was confusing. I sat with sales to hear '
        'the questions prospects kept asking, then rebuilt the page around '
        'those questions. I tracked conversion before and after in '
        'Amplitude. It rose from 9 to 14 percent, and sales stopped '
        'getting the same three questions.',
  ),
  FeedbackCase(
    id: 'priya-weak-ramble',
    candidateId: 'priya',
    question: 'Describe a time you used data to make a decision.',
    quality: AnswerQuality.weak,
    answer:
        'Data is everywhere these days and I think it is really important '
        'for marketing. There are lots of tools. I have used some of them. '
        'It depends on the situation really, you have to look at the '
        'numbers and decide what to do with them in the end.',
  ),
];
