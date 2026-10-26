import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

class _Section {
  const _Section(this.title, this.icon, this.color, this.intro, {this.steps = const [], this.tips = const [], this.route});
  final String title;
  final IconData icon;
  final Color color;
  final String intro;
  final List<String> steps;
  final List<String> tips;

  /// Screen the "Open" button jumps to.
  final String? route;

  bool matches(String q) => ('$title $intro ${steps.join(' ')} ${tips.join(' ')}').toLowerCase().contains(q);
}

const _purple = Color(0xFF6D5DF6);
const _blue = Color(0xFF2563EB);
const _orange = Color(0xFFF08A24);
const _green = Color(0xFF2E9E5B);
const _red = Color(0xFFE5484D);
const _teal = Color(0xFF0EA5A5);

/// Written for the phone app, not the web console: every step names what you
/// see and tap on the mobile screens.
const _sections = <_Section>[
  _Section(
    'Getting started',
    Icons.rocket_launch_rounded,
    _purple,
    'Sign in once and the app keeps you signed in on this phone.',
    steps: [
      'Enter your Company (tenant) name, for example the name in your company web address.',
      'Enter your work email or employee code, then your password.',
      'Tap Sign in. You land on the Dashboard.',
      'Use the bottom bar for Home, Attendance, Projects and Menu. The Menu tab opens the full sidebar with every feature.',
    ],
    tips: [
      'Signing in on your phone does not sign you out of the website, and the other way round.',
      'Pull down on most screens to refresh them.',
    ],
  ),
  _Section(
    'Dashboard',
    Icons.dashboard_rounded,
    _blue,
    'One screen for your day, from top to bottom.',
    steps: [
      'Punch tiles: Time In, Time Out, Meal Start, Meal End, plus a live clock and your shift.',
      'Pending counts for your leave, punch and overtime requests.',
      'Work Hours: last week, split into regular and extra hours.',
      'Annual leave used and left, and your time wallets.',
      'To-do tasks, upcoming meetings (tap Join Meet), notices, quick actions, announcements and recent activity.',
    ],
    tips: ['Tap your photo at the top to open your profile. Tap the bell for notifications.'],
    route: '/',
  ),
  _Section(
    'Punching in and out',
    Icons.fingerprint_rounded,
    _orange,
    'Clock in, take your meal break and clock out right from the Dashboard or Attendance tab.',
    steps: [
      'Tap Time In when your day starts, then confirm. Your time is recorded with the server clock, not your phone clock.',
      'Tap Meal Start when you stop for a meal and Meal End when you are back.',
      'Tap Break for a short break. Tap Resume to continue working.',
      'Tap Time Out and confirm to finish. If you leave before your shift ends, the app asks for a reason.',
    ],
    tips: [
      'Allow location when your phone asks. If your company requires being at the office, the punch is checked against it.',
      'If you see "Access denied", your current network is not allowed. Connect to your office network or ask your administrator.',
      'Forgot to punch? Send a Punch Request from the menu.',
      'Each punch tile turns green with its time once it is recorded.',
    ],
    route: '/attendance',
  ),
  _Section(
    'My Attendance',
    Icons.event_available_rounded,
    _green,
    'Your clock-in history and early-leave records.',
    steps: [
      'Open the Attendance tab. Today shows your punches, History lists your past days, and Early leave lists days you left before your shift ended.',
      'Each day shows worked hours and whether you were on time, late or absent.',
    ],
    tips: ['A day only counts for payroll once it is cleared. If a day looks stuck, send a Punch Request.'],
    route: '/attendance',
  ),
  _Section(
    'Leave, overtime and other requests',
    Icons.assignment_turned_in_rounded,
    _teal,
    'Send requests to your supervisor or HR and follow their status.',
    steps: [
      'Menu > Attendance & Time > Leave Request, Overtime Request, Punch Request or Work From Home.',
      'Tap the + button, fill in the form and submit. The form matches the website.',
      'Watch the status chip: Pending, Approved or Rejected. You get a notification when it changes.',
      'You can edit a request while it is still Pending.',
    ],
    tips: [
      'For leave, choose the type first. Paid leave does not use a wallet; other types pick your wallet with the highest balance.',
      'Attachments can be JPG, PNG or PDF, up to 2 MB each.',
    ],
    route: '/leave-request',
  ),
  _Section(
    'Time wallet and holidays',
    Icons.account_balance_wallet_rounded,
    _purple,
    'See your leave and overtime balances and your company holidays.',
    steps: [
      'Menu > Time Wallet to see each of your balances.',
      'Menu > Holiday Calendar to see upcoming company holidays.',
    ],
    route: '/time-wallet',
  ),
  _Section(
    'My Payroll',
    Icons.payments_rounded,
    _green,
    'Your salary, payslips and payment details, protected by your phone lock.',
    steps: [
      'Open Menu > My Payroll. Confirm with your fingerprint, face or phone PIN.',
      'Overview shows base salary, allowances, deductions, taxes, net pay and your next payday.',
      'Payslips lists each pay period. Tap one for the full breakdown.',
      'Tap the download icon, or Download payslip PDF, to save or open your payslip.',
      'Payment shows your bank details with the account number partly hidden.',
    ],
    tips: ['Screenshots are blocked on the payroll screens to protect your pay details.', 'Only approved or paid payslips appear.'],
    route: '/payroll',
  ),
  _Section(
    'Projects and tasks',
    Icons.view_kanban_rounded,
    _blue,
    'See the projects and tasks assigned to you.',
    steps: [
      'Open the Projects tab.',
      'Tap a project to see Overview, Tasks, Files and Members.',
      'Tap a task to read the details and update it.',
    ],
    route: '/projects',
  ),
  _Section(
    'Meetings, calendar and notes',
    Icons.video_call_rounded,
    _red,
    'Plan your time and keep your own notes.',
    steps: [
      'Menu > Collaboration > My Meetings lists your meetings. Tap Join to open the meeting link.',
      'My Calendar shows meetings, holidays, leave and your tasks together.',
      'My Notebook is for your private notes and checklists.',
    ],
    route: '/meetings',
  ),
  _Section(
    'Notices and events',
    Icons.campaign_rounded,
    _orange,
    'Company announcements and events.',
    steps: [
      'Open Menu > Notices & Events.',
      'Open an item to read it and download attachments.',
      'For events, choose Going, Maybe or Not going. Some notices ask you to Acknowledge them.',
    ],
    route: '/notices',
  ),
  _Section(
    'Notifications',
    Icons.notifications_active_rounded,
    _purple,
    'Updates arrive live while the app is open.',
    steps: [
      'The bell shows a red number for unread items.',
      'A message slides in when something new arrives. Tap View to go straight to it.',
      'Open the bell for the full list. Tap an item to open it, or Mark all read.',
    ],
    tips: ['If live updates pause, the app checks again every 30 seconds and when you reopen it.'],
    route: '/notifications',
  ),
  _Section(
    'Files and documents',
    Icons.folder_rounded,
    _teal,
    'Company files, official documents and document requests.',
    steps: [
      'Menu > Documents & Files > Files for shared company files.',
      'Official Documents holds letters and certificates issued to you.',
      'Document Requests lets you ask for a new document and track the request.',
      'Tap a file to download and open it with another app.',
    ],
    route: '/files',
  ),
  _Section(
    'My assets and expense claims',
    Icons.inventory_2_rounded,
    _blue,
    'Equipment assigned to you and money you want back.',
    steps: [
      'Menu > My Assets shows equipment you hold and when it is due back.',
      'Menu > Workspace > My Expense Claims: tap +, enter amount, date and category, attach the receipt and submit.',
    ],
    route: '/assets',
  ),
  _Section(
    'Report an incident',
    Icons.shield_rounded,
    _red,
    'Raise a concern privately with management.',
    steps: [
      'Open Menu > Help Center > Report an Incident, then tap Report.',
      'Choose a category, add a title, severity and description. Attach photos or a PDF if useful.',
      'Turn on Submit anonymously if you do not want your name attached.',
      'Anonymous report: save the reference number shown after submitting. Use "Check status" with it later.',
    ],
    tips: ['The person reviewing your report is kept confidential and your colleagues cannot see it.'],
    route: '/incidents',
  ),
  _Section(
    'Help & Feedback',
    Icons.support_agent_rounded,
    _purple,
    'Ask a question, report a problem or share feedback with the support team.',
    steps: [
      'Open Menu > Help Center > Help & Feedback, then tap New Request.',
      'Write a subject and description, pick a category and priority, and attach screenshots if you like.',
      'Tap a request to read replies and answer. You can close it when solved, or reopen it later.',
    ],
    tips: ['A blue "new" badge means the team replied.'],
    route: '/support',
  ),
  _Section(
    'My profile',
    Icons.account_circle_rounded,
    _green,
    'Your details as HR has them.',
    steps: [
      'Tap your photo on the Dashboard, or open the sidebar and tap your name.',
      'Review personal, employment, work schedule and emergency contact details.',
      'Wrong information? Ask HR to correct it. Your national ID is partly hidden for safety.',
    ],
    route: '/profile',
  ),
  _Section(
    'Security and signing out',
    Icons.lock_rounded,
    _orange,
    'Keep your account safe.',
    steps: [
      'Open the sidebar and tap Sign out when you hand your phone to someone else.',
      'Payroll needs your fingerprint, face or PIN each time you open it.',
      'Use a screen lock on your phone.',
    ],
    tips: ['If the app says your session expired, just sign in again.', 'Never share your password. Support will never ask for it.'],
  ),
  _Section(
    'Troubleshooting',
    Icons.build_circle_rounded,
    _red,
    'Quick fixes for common problems.',
    steps: [
      '"Access denied" when punching: your network is not allowed. Use your office network or contact your administrator.',
      '"Cannot reach server": check your internet connection and try again.',
      'Punch says location is off: turn on location in your phone settings and allow it for the app.',
      'A screen is empty or old: pull down to refresh.',
      'Notifications not showing: open the app and check the bell. Make sure you are signed in.',
      'Still stuck: open Menu > Help Center > Help & Feedback and send us a request with a screenshot.',
    ],
  ),
];

/// Mobile app guide: searchable, expandable topics with an "Open" shortcut to each screen.
class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key});
  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  String _q = '';
  int? _open;

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = [for (final s in _sections) if (q.isEmpty || s.matches(q)) s];
    return ScreenFrame(
      title: 'App Guide',
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
        FadeSlideIn(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF), Color(0xFF7FB8F5)], begin: Alignment.topLeft, end: Alignment.bottomRight),
              boxShadow: [BoxShadow(color: _purple.withValues(alpha: 0.3), blurRadius: 24, offset: const Offset(0, 10))],
            ),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(16)),
                child: const Icon(Icons.auto_stories_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('NidusTime Mobile Guide', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                  SizedBox(height: 3),
                  Text('Everything you can do in the app, step by step.', style: TextStyle(color: Colors.white, fontSize: 13, height: 1.3)),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          onChanged: (v) => setState(() {
            _q = v;
            _open = null;
          }),
          decoration: const InputDecoration(labelText: 'Search the guide', hintText: 'e.g. payslip, punch, leave', prefixIcon: Icon(Icons.search_rounded)),
        ),
        const SizedBox(height: 14),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: Text('No topics match your search.', style: TextStyle(color: kMuted))),
          ),
        for (var i = 0; i < list.length; i++)
          FadeSlideIn(
            index: i.clamp(0, 8),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _tile(list[i], expanded: q.isNotEmpty ? list.length == 1 || _open == i : _open == i, onToggle: () => setState(() => _open = _open == i ? null : i)),
            ),
          ),
      ]),
    );
  }

  Widget _tile(_Section s, {required bool expanded, required VoidCallback onToggle}) {
    return GlassPanel(
      radius: 18,
      padding: EdgeInsets.zero,
      child: Column(children: [
        Pressable(
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: s.color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(13)),
                child: Icon(s.icon, color: s.color),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(s.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: kInk))),
              AnimatedRotation(turns: expanded ? 0.5 : 0, duration: const Duration(milliseconds: 250), child: const Icon(Icons.keyboard_arrow_down_rounded, color: kMuted)),
            ]),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.intro, style: const TextStyle(color: kMuted, fontSize: 13.5, height: 1.4)),
                    if (s.steps.isNotEmpty) const SizedBox(height: 10),
                    for (var i = 0; i < s.steps.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            margin: const EdgeInsets.only(top: 1),
                            decoration: BoxDecoration(color: s.color, shape: BoxShape.circle),
                            child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(s.steps[i], style: const TextStyle(fontSize: 14, color: kInk, height: 1.4))),
                        ]),
                      ),
                    if (s.tips.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: const Color(0xFFFFF8E6), border: Border.all(color: const Color(0xFFF5E2A8)), borderRadius: BorderRadius.circular(12)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Row(children: [
                            Icon(Icons.lightbulb_rounded, size: 16, color: Color(0xFFB7791F)),
                            SizedBox(width: 6),
                            Text('Good to know', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: Color(0xFF8A5A00))),
                          ]),
                          const SizedBox(height: 6),
                          for (final t in s.tips)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const Text('•  ', style: TextStyle(color: Color(0xFF8A5A00))),
                                Expanded(child: Text(t, style: const TextStyle(fontSize: 13, color: Color(0xFF5C4300), height: 1.35))),
                              ]),
                            ),
                        ]),
                      ),
                    ],
                    if (s.route != null) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          onPressed: () => context.go(s.route!),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('Open'),
                        ),
                      ),
                    ],
                  ]),
                )
              : const SizedBox(width: double.infinity),
        ),
      ]),
    );
  }
}
