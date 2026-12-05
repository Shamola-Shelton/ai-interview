// The evaluation set: 200 interview questions in 11 categories and 6
// fictional candidates (rich, thin and empty CVs). Pure Dart, no network, so a
// test can check its shape. Run it with `dart run tool/eval_answers.dart`.
//
// Every candidate is invented. Do not paste real CVs into this file.

/// One interview question. [usesCv] is false when a strong answer need not
/// draw on the candidate's own background, so naming the CV is not scored.
class EvalQuestion {
  const EvalQuestion(this.id, this.category, this.text, {required this.usesCv});

  final String id;
  final String category;
  final String text;
  final bool usesCv;
}

/// How much a candidate's CV gives an answer to work with.
enum CvRichness { rich, thin, none }

class EvalCandidate {
  const EvalCandidate({
    required this.id,
    required this.name,
    required this.role,
    required this.cv,
    required this.job,
    required this.richness,
  });

  final String id;
  final String name;
  final String role;
  final String cv;
  final String job;
  final CvRichness richness;
}

class _Category {
  const _Category(this.name, this.usesCv, this.questions);

  final String name;
  final bool usesCv;
  final List<String> questions;
}

const _categories = [
  _Category('intro', true, [
    'Tell me about yourself.',
    'Walk me through your CV.',
    'Give me a two-minute summary of your career so far.',
    'What are you most proud of in your career?',
    'How would you describe yourself in three words?',
    'What makes you different from other candidates?',
    'What is the most important thing we should know about you?',
    'How did you get into this field?',
    'What do you do outside work that makes you better at your job?',
    'Summarise your experience as it relates to this role.',
    'What would you say is your strongest skill, and how have you proved it?',
    'What have you been working on most recently?',
  ]),
  _Category('motivation', true, [
    'Why do you want this role?',
    'Why do you want to work here?',
    'Why are you leaving your current job?',
    'What attracted you to this position?',
    'What do you know about our company?',
    'What are you looking for in your next role?',
    'Why should we hire you?',
    'What motivates you at work?',
    'Why this industry?',
    'What would make you leave a job after only a year?',
    'Where do you see yourself in five years?',
    'How does this role fit your long-term plans?',
    'What part of this job description excites you most?',
    'What part of this job worries you?',
    'What would you want to learn in this role?',
  ]),
  _Category('behavioral', true, [
    'Tell me about a time you disagreed with a teammate.',
    'Describe a project you are most proud of.',
    'Tell me about a time you had to learn something quickly.',
    'Give me an example of influencing without authority.',
    'Tell me about a decision you made with incomplete data.',
    'Describe a time you improved a process.',
    'Tell me about a time you went above and beyond.',
    'Describe a time you worked with a difficult colleague.',
    'Tell me about a time you had to persuade someone.',
    'Give an example of when you took initiative.',
    'Describe a time you managed competing priorities.',
    'Tell me about a time you worked under a tight deadline.',
    'Describe a time you received feedback you disagreed with.',
    'Tell me about a time you helped a struggling teammate.',
    'Describe the hardest problem you have solved.',
    'Tell me about a time you had to adapt to a big change.',
    'Give an example of a goal you set and achieved.',
    'Tell me about a time you worked with a stakeholder who was unhappy.',
    'Describe a time you had to deliver bad news.',
    'Tell me about a time you saved time or money.',
    'Describe a time you had to work with limited resources.',
    'Tell me about a time you spotted a problem before anyone else.',
    'Give an example of how you handle ambiguity.',
    'Describe a time you changed your mind.',
    'Tell me about a time you worked across teams.',
    'Describe a time you simplified something complicated.',
    'Tell me about a time you had to say no.',
    'Give an example of a risk you took that paid off.',
    'Describe a time you took ownership of something outside your role.',
    'Tell me about a time you had to learn from a customer.',
    'Describe a time you balanced quality against speed.',
    'Tell me about a time you onboarded someone new.',
    'Describe a time you worked on something with no clear owner.',
    'Tell me about a time you had to make an unpopular decision.',
    'Describe a time you built something from scratch.',
    'Tell me about a time you disagreed with your manager.',
    'Give an example of a time you used data to make a decision.',
    'Describe a time you coordinated a launch or release.',
    'Tell me about a time you exceeded expectations.',
    'Describe a time you mentored someone.',
    'Tell me about a time you kept a project on track when it was slipping.',
    'Describe a time you had to rebuild trust.',
    'Tell me about a time you worked remotely or with a distributed team.',
    'Give an example of a time you improved a relationship at work.',
    'Describe a time you had to prioritise the customer over your own plan.',
    'Tell me about a time you had to explain something technical to a layperson.',
    'Describe a time you handled a conflict between two other people.',
    'Tell me about a time you worked on a long project and stayed motivated.',
    'Describe a time you handled a sudden crisis.',
    'Tell me about a time you made a process more reliable.',
  ]),
  _Category('setback', true, [
    'What is your biggest weakness?',
    'Explain a time you failed and what you learned.',
    'Tell me about a time you missed a deadline.',
    'Describe a mistake you made at work and how you fixed it.',
    'Tell me about a project that did not go to plan.',
    'Describe a time you received harsh criticism.',
    'What is the biggest risk you took that did not work out?',
    'Tell me about a time you let a teammate down.',
    'What would you do differently if you could redo your last project?',
    'Describe a time you underestimated a task.',
    'Tell me about a time you were wrong.',
    'What is an area you are still working to improve?',
    'Describe a time you felt overwhelmed and how you coped.',
    'Tell me about a time a decision of yours had a bad result.',
    'What is the toughest feedback you have been given?',
  ]),
  _Category('leadership', true, [
    'Describe your leadership style.',
    'Tell me about a time you led a team through a hard period.',
    'How do you motivate people who are not motivated?',
    'Tell me about a time you had to manage underperformance.',
    'How do you delegate?',
    'Describe a time you led without a formal title.',
    'How do you give difficult feedback?',
    'How do you build trust with a new team?',
    'Tell me about a time you resolved conflict on your team.',
    'How do you make sure everyone on a team is heard?',
    'Describe how you set goals for a team.',
    'Tell me about a time you developed someone on your team.',
    'How do you handle a team member who disagrees with the plan?',
    'Describe a time you had to make a call with the team split.',
    'What does good leadership look like to you?',
  ]),
  _Category('situational', false, [
    'How would you handle a production incident at 2am?',
    "What would you do if you disagreed with your manager's call?",
    'How would you approach your first week if the team had no docs?',
    'How do you prioritise when everything is urgent?',
    'What would you do if you realised you made a mistake that no one had noticed?',
    'How would you handle two stakeholders who want opposite things?',
    'What would you do if a deadline became impossible?',
    'How would you handle a teammate who is not pulling their weight?',
    'What would you do if you were given a task you did not know how to do?',
    'How would you handle an angry customer?',
    'What would you do if you found a serious problem right before a launch?',
    'How would you decide between two good options with little time?',
    'What would you do if your manager asked you to cut a corner on quality?',
    'How would you handle being asked to take on more than you can do?',
    'What would you do if a colleague took credit for your work?',
    'How would you handle a vague request from a senior leader?',
    'What would you do if priorities changed halfway through a project?',
    'How would you handle a disagreement about the direction of a project?',
    'What would you do in your first 30 days?',
    'How would you handle a team member who is consistently late?',
    'What would you do if you saw a colleague breaking a rule?',
    'How would you handle receiving conflicting instructions?',
    'What would you do if a project you owned was failing?',
    'How would you approach learning a new tool in a week?',
    'What would you do if you disagreed with a company policy?',
    'How would you handle a customer request that is outside our scope?',
    'What would you do if you were asked to lead a project in an area you do not know?',
    'How would you handle a sudden drop in team morale?',
    'What would you do if you inherited a messy project?',
    'How would you plan your first 90 days?',
    'How would you handle a big mistake by a teammate?',
    'What would you do if feedback from two people contradicted?',
    'How would you handle working for a manager who micromanages?',
    'What would you do if you had to deliver a project with half the team?',
    'How would you handle an urgent request on a day off?',
  ]),
  _Category('role_knowledge', false, [
    'How do you stay current in your field?',
    'How do you make sure your work is high quality?',
    'How do you explain technical work to non-technical people?',
    'What does success look like in your first 90 days?',
    'How do you measure the impact of your work?',
    'What tools or methods do you rely on most, and why?',
    'How do you decide what not to do?',
    'How do you plan your week?',
    'What does good teamwork look like?',
    'How do you handle documentation?',
    'How do you manage your time when working alone?',
    'How do you approach a new problem you have not seen before?',
    'What do you think are the biggest challenges in this role?',
    'How do you handle repetitive tasks?',
    'What is your approach to working with deadlines?',
    'How do you receive and act on feedback?',
    'How do you keep stakeholders informed?',
    'What makes a good manager in your view?',
    'How do you balance detail with the big picture?',
    'What trends in your field are you watching?',
  ]),
  _Category('culture', false, [
    'What kind of work environment do you do best in?',
    'How do you handle working in a fast-changing company?',
    'What does a good team culture look like to you?',
    'How do you feel about working with people from different backgrounds?',
    'How do you handle disagreement in a team?',
    'What kind of manager brings out your best?',
    'What do you value most in a workplace?',
    'How do you deal with stress at work?',
    'How do you feel about feedback in public?',
    'How do you prefer to communicate: chat, calls or documents?',
    'How do you handle working late when needed?',
    'What would your coworkers say it is like to work with you?',
    'What would your last manager say about you?',
    'Tell me about a team you enjoyed working in and why.',
    'How do you contribute to a positive team culture?',
  ]),
  _Category('logistics', false, [
    'What are your salary expectations?',
    'When could you start?',
    'Are you interviewing anywhere else?',
    'Are you comfortable with travel or relocating?',
    'Do you have any questions for us?',
    'Is there anything on your CV you would like to explain?',
    'Why is there a gap in your CV?',
    'How do you feel about working on-site, remote or hybrid?',
    'What notice period do you have?',
    'Is there anything that would stop you from taking this job?',
  ]),
  _Category('curveball', false, [
    'If you were an animal, which would you be?',
    'Sell me this pen.',
    'How many windows are there in this city?',
    'What is a book or idea that changed how you work?',
    'What would you do with a free day at work?',
    'What is the most interesting thing you learned this year?',
    'If you could change one thing about your last job, what would it be?',
    'Teach me something in two minutes.',
  ]),
  _Category('small_talk', false, [
    'How was your journey here today?',
    'How are you doing today?',
    'Did you find us easily?',
    'Can I get you a coffee or water?',
    'Thanks for making time. Is now still a good time to talk?',
  ]),
];

/// All 200 questions, with stable ids like `behavioral-07`.
final List<EvalQuestion> evalQuestions = [
  for (final c in _categories)
    for (var i = 0; i < c.questions.length; i++)
      EvalQuestion(
        '${c.name}-${(i + 1).toString().padLeft(2, '0')}',
        c.name,
        c.questions[i],
        usesCv: c.usesCv,
      ),
];

/// Category names, in order.
final List<String> evalCategories = [for (final c in _categories) c.name];

const evalCandidates = [
  EvalCandidate(
    id: 'jordan',
    name: 'Jordan',
    role: 'Senior Backend Engineer',
    richness: CvRichness.rich,
    cv: '''
SUMMARY
Backend engineer with 7 years building payment and data platforms.

EXPERIENCE
Northwind Payments, Senior Software Engineer, 2021 - present
- Moved the ledger service from MySQL to PostgreSQL with zero downtime, cutting p99 latency from 480ms to 120ms.
- Built an idempotent payouts API in Go handling 2M requests per day.
- Led on-call rotation of 6 engineers; reduced pages by 35% with better alerting in Grafana.

Brightlane Analytics, Software Engineer, 2018 - 2021
- Built Kafka ingestion pipelines processing 40k events per second.
- Mentored 3 junior engineers.

SKILLS
Go, Python, PostgreSQL, Kafka, Kubernetes, Terraform, AWS
''',
    job:
        'Senior Backend Engineer at a fintech. Own reliable, scalable '
        'payment APIs in Go on Kubernetes. Lead incident response, mentor '
        'engineers, work with product on roadmap trade-offs.',
  ),
  EvalCandidate(
    id: 'priya',
    name: 'Priya',
    role: 'Product Marketing Manager',
    richness: CvRichness.rich,
    cv: '''
SUMMARY
Product marketer with 5 years in B2B SaaS launches.

EXPERIENCE
Cobalt CRM, Product Marketing Manager, 2022 - present
- Ran the launch of Cobalt Insights, reaching 1,200 paying teams in 6 months.
- Rebuilt the pricing page with sales; trial-to-paid conversion rose from 9% to 14%.
- Interviewed 45 customers to build the first buyer personas.

Fernhill Software, Marketing Associate, 2020 - 2022
- Wrote the competitive battlecards used by a 20-person sales team.
- Grew the newsletter from 3k to 11k subscribers.

SKILLS
Positioning, pricing, customer research, HubSpot, Amplitude
''',
    job:
        'Product Marketing Manager for a B2B analytics product. Own '
        'positioning and launches, partner with sales enablement, run '
        'customer research, and drive adoption metrics.',
  ),
  EvalCandidate(
    id: 'sam',
    name: 'Sam',
    role: 'Registered Nurse, Emergency Department',
    richness: CvRichness.rich,
    cv: '''
SUMMARY
Registered nurse with 6 years in acute care, the last 3 in emergency.

EXPERIENCE
St Aldric Hospital, Emergency Department RN, 2022 - present
- Triage and resuscitation in a 40-bed department seeing about 300 patients a day.
- Charge nurse on night shifts for 12 months, supervising 8 nurses.
- Introduced a handover checklist adopted by the whole department.

Meadowbank General, Medical-Surgical RN, 2018 - 2022
- Cared for 6 to 8 patients per shift on a 30-bed ward.
- Preceptor for 4 new graduate nurses.

EDUCATION AND LICENCES
BSN, RN licence, ACLS, PALS
''',
    job:
        'Emergency Department Registered Nurse at a regional trauma '
        'centre. Rapid triage, resuscitation, teamwork under pressure, '
        'clear handovers and support for junior staff.',
  ),
  EvalCandidate(
    id: 'alex',
    name: 'Alex',
    role: 'Junior Software Developer',
    richness: CvRichness.thin,
    cv: '''
EDUCATION
BSc Computer Science, Eastfield University, 2025

PROJECTS
- Course project: a web app for booking study rooms, built with a team of 4 in React and Node.
- Final-year project: a simple recommendation tool for local events.

SKILLS
JavaScript, Python, React, Git
''',
    job:
        'Junior Software Developer at a product company. Build features '
        'with a small team, write tests, learn quickly and take feedback '
        'well.',
  ),
  EvalCandidate(
    id: 'maria',
    name: 'Maria',
    role: 'UX Designer (career changer)',
    richness: CvRichness.thin,
    cv: '''
SUMMARY
Secondary school teacher for 9 years, moving into UX design.

EXPERIENCE
Hillcrest Academy, Teacher, 2016 - present
- Taught 150 students a year and planned lessons for mixed abilities.
- Redesigned the department's homework tracker with a colleague.

TRAINING
UX design certificate, 2025. Two portfolio case studies: a library app and a food bank website.

SKILLS
Figma, user interviews, usability testing basics
''',
    job:
        'UX Designer at a software company. Run user research, design '
        'flows and prototypes, test with users, and work with engineers '
        'and product managers.',
  ),
  EvalCandidate(
    id: 'nocv',
    name: 'Chris',
    role: 'Customer Support Specialist',
    richness: CvRichness.none,
    cv: '',
    job:
        'Customer Support Specialist for a subscription app. Answer '
        'customers by chat and email, solve problems quickly and kindly, '
        'and pass product feedback to the team.',
  ),
];
