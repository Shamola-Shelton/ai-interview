/// Curated interview questions by role, for practice without a recording:
/// pick one and the session starts on it.
library;

class QuestionPack {
  const QuestionPack({
    required this.id,
    required this.title,
    required this.keywords,
    required this.questions,
  });

  final String id;
  final String title;

  /// Words in a target role that make this pack the most relevant.
  final List<String> keywords;
  final List<String> questions;

  /// [packs] with the ones matching [targetRole] first, then the general
  /// ones, in their usual order otherwise.
  static List<QuestionPack> forRole(String targetRole) {
    final role = targetRole.toLowerCase();
    bool matches(QuestionPack p) => p.keywords.any(role.contains);
    return [...packs.where(matches), ...packs.where((p) => !matches(p))];
  }
}

const packs = <QuestionPack>[
  QuestionPack(
    id: 'core',
    title: 'Every interview',
    keywords: [],
    questions: [
      'Tell me about yourself.',
      'Why do you want this job?',
      'Why are you leaving your current role?',
      'What is your greatest strength?',
      'What is your biggest weakness?',
      'Tell me about a time you failed.',
      'Describe a conflict with a colleague and how you handled it.',
      'Where do you see yourself in five years?',
      'Why should we hire you?',
      'Do you have any questions for us?',
    ],
  ),
  QuestionPack(
    id: 'software',
    title: 'Software engineer',
    keywords: [
      'software',
      'engineer',
      'developer',
      'backend',
      'frontend',
      'devops',
      'sre',
    ],
    questions: [
      'Walk me through the most complex system you have built.',
      'Tell me about a production incident you handled.',
      'How do you decide between building and buying a component?',
      'How would you design a URL shortener?',
      'Tell me about a time you disagreed with a technical decision.',
      'How do you make sure your code is well tested?',
      'Describe a time you improved performance significantly.',
      'How do you handle technical debt?',
      'Tell me about a time you mentored another engineer.',
      'How do you keep up with new technologies?',
    ],
  ),
  QuestionPack(
    id: 'product',
    title: 'Product manager',
    keywords: ['product', 'pm', 'owner'],
    questions: [
      'Tell me about a product you launched from idea to release.',
      'How do you decide what to build next?',
      'Tell me about a time you said no to a stakeholder.',
      'How do you measure the success of a feature?',
      'Describe a time data changed your mind.',
      'How would you improve our product?',
      'Tell me about a launch that did not go to plan.',
      'How do you work with engineers when scope has to be cut?',
    ],
  ),
  QuestionPack(
    id: 'data',
    title: 'Data and analytics',
    keywords: ['data', 'analyst', 'analytics', 'scientist', 'bi '],
    questions: [
      'Tell me about an analysis that changed a business decision.',
      'How do you explain a complex result to a non-technical audience?',
      'Describe a time your data was wrong or incomplete.',
      'How would you design an A/B test for a new checkout page?',
      'Which metrics would you track for a subscription app?',
      'Tell me about a dashboard or model you built and who used it.',
      'How do you decide which tools to use for an analysis?',
    ],
  ),
  QuestionPack(
    id: 'sales',
    title: 'Sales and account management',
    keywords: ['sales', 'account', 'business development', 'bdr', 'sdr'],
    questions: [
      'Walk me through your sales process.',
      'Tell me about your biggest deal and how you closed it.',
      'Tell me about a deal you lost and what you learned.',
      'How do you handle an objection on price?',
      'How do you hit your number in a slow quarter?',
      'Sell me this pen.',
      'How do you keep existing customers growing?',
    ],
  ),
  QuestionPack(
    id: 'customer',
    title: 'Customer service and support',
    keywords: [
      'customer',
      'support',
      'service',
      'success',
      'call centre',
      'call center',
    ],
    questions: [
      'Tell me about a time you turned an angry customer around.',
      'How do you handle a customer asking for something you cannot do?',
      'Describe a time you went beyond what was expected for a customer.',
      'How do you stay calm with many tickets waiting?',
      'Tell me about feedback from a customer that changed how you work.',
      'How do you handle a mistake you made with a customer?',
    ],
  ),
  QuestionPack(
    id: 'healthcare',
    title: 'Nursing and healthcare',
    keywords: [
      'nurse',
      'nursing',
      'health',
      'care',
      'clinical',
      'medical',
      'doctor',
      'pharmac',
    ],
    questions: [
      'Why did you choose this area of care?',
      'Tell me about a time you advocated for a patient.',
      'How do you prioritise when several patients need you at once?',
      'Describe a time you made or caught a clinical error.',
      'How do you handle a difficult family member?',
      'Tell me about working under pressure on a busy shift.',
      'How do you look after your own wellbeing in this work?',
    ],
  ),
  QuestionPack(
    id: 'marketing',
    title: 'Marketing',
    keywords: [
      'marketing',
      'brand',
      'growth',
      'content',
      'social media',
      'seo',
    ],
    questions: [
      'Tell me about a campaign you ran and its results.',
      'How do you decide where to spend a limited budget?',
      'Describe a campaign that failed and what you changed.',
      'How would you grow our audience in the next six months?',
      'How do you measure brand impact?',
      'Tell me about working with sales or product on a launch.',
    ],
  ),
  QuestionPack(
    id: 'finance',
    title: 'Finance and accounting',
    keywords: [
      'finance',
      'financial',
      'account',
      'audit',
      'tax',
      'analyst',
      'controller',
    ],
    questions: [
      'Walk me through a model or forecast you built.',
      'Tell me about a time you found an error in the numbers.',
      'How do you explain a variance to a manager outside finance?',
      'Describe how you handled a tight month-end close.',
      'How do you make sure your work is accurate under time pressure?',
      'Tell me about a cost saving you identified.',
    ],
  ),
  QuestionPack(
    id: 'teaching',
    title: 'Teaching and education',
    keywords: ['teach', 'teacher', 'tutor', 'lecturer', 'education', 'school'],
    questions: [
      'Describe a lesson that went really well and why.',
      'How do you support a student who is falling behind?',
      'Tell me about managing a difficult class.',
      'How do you work with parents who disagree with you?',
      'How do you know your students have learned something?',
      'Tell me about a time you changed your teaching after feedback.',
    ],
  ),
  QuestionPack(
    id: 'graduate',
    title: 'Graduate and first job',
    keywords: [
      'graduate',
      'intern',
      'junior',
      'entry',
      'trainee',
      'apprentice',
    ],
    questions: [
      'Tell me about a project from your studies you are proud of.',
      'Why did you choose your degree?',
      'Tell me about a time you worked in a team.',
      'How do you manage your time with several deadlines?',
      'Tell me about a time you learned something quickly.',
      'What do you know about our company?',
    ],
  ),
  QuestionPack(
    id: 'leadership',
    title: 'Managers and leaders',
    keywords: ['manager', 'lead', 'head of', 'director', 'principal', 'chief'],
    questions: [
      'How would your team describe you as a manager?',
      'Tell me about a time you managed an underperformer.',
      'Describe a hard decision you made that was unpopular.',
      'How do you grow the people on your team?',
      'Tell me about a time you led a team through change.',
      'How do you set priorities for your team?',
    ],
  ),
];
