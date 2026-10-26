import 'package:flutter/material.dart';

class MenuItem {
  const MenuItem(this.title, this.path, this.icon);
  final String title;
  final String path;
  final IconData icon;
}

class MenuGroup {
  const MenuGroup(this.title, this.icon, this.items);
  final String title;
  final IconData icon;
  final List<MenuItem> items;
}

/// Mirrors the web employee sidebar hierarchy. Single source of truth for the
/// menu screen, routing and the module checklist.
const menuTree = <MenuGroup>[
  MenuGroup('Overview', Icons.dashboard_rounded, [
    MenuItem('Employee Dashboard', '/', Icons.dashboard_rounded),
  ]),
  MenuGroup('Workspace', Icons.workspaces_rounded, [
    MenuItem('Best Employees', '/best-employees', Icons.emoji_events_rounded),
    MenuItem('My Expense Claims', '/expense-claims', Icons.receipt_long_rounded),
    MenuItem('My Payroll', '/payroll', Icons.payments_rounded),
  ]),
  MenuGroup('Attendance & Time', Icons.schedule_rounded, [
    MenuItem('My Attendance', '/attendance', Icons.fingerprint_rounded),
    MenuItem('Punch Request', '/punch-request', Icons.touch_app_rounded),
    MenuItem('Leave Request', '/leave-request', Icons.beach_access_rounded),
    MenuItem('Overtime Request', '/overtime-request', Icons.more_time_rounded),
    MenuItem('Work From Home', '/work-from-home', Icons.home_work_rounded),
    MenuItem('My Visits', '/visits', Icons.place_rounded),
    MenuItem('Time Wallet', '/time-wallet', Icons.account_balance_wallet_rounded),
    MenuItem('Holiday Calendar', '/holidays', Icons.celebration_rounded),
  ]),
  MenuGroup('My Activity', Icons.monitor_heart_rounded, [
    MenuItem('My Activity', '/activity', Icons.insights_rounded),
    MenuItem('My Activity Report', '/activity-report', Icons.assessment_rounded),
    MenuItem('My Screenshots', '/screenshots', Icons.screenshot_monitor_rounded),
    MenuItem('Meeting Summaries', '/meeting-summaries', Icons.summarize_rounded),
  ]),
  MenuGroup('My Assets', Icons.inventory_2_rounded, [
    MenuItem('My Assets', '/assets', Icons.inventory_2_rounded),
  ]),
  MenuGroup('Collaboration', Icons.groups_rounded, [
    MenuItem('My Calendar', '/calendar', Icons.calendar_month_rounded),
    MenuItem('My Meetings', '/meetings', Icons.video_call_rounded),
    MenuItem('My Projects', '/projects', Icons.view_kanban_rounded),
    MenuItem('My Notebook', '/notebook', Icons.menu_book_rounded),
    MenuItem('Notices & Events', '/notices', Icons.campaign_rounded),
  ]),
  MenuGroup('Documents & Files', Icons.folder_rounded, [
    MenuItem('Files', '/files', Icons.folder_open_rounded),
    MenuItem('Official Documents', '/official-documents', Icons.verified_rounded),
    MenuItem('Document Requests', '/document-requests', Icons.description_rounded),
  ]),
  MenuGroup('Help Center', Icons.help_center_rounded, [
    MenuItem('Report an Incident', '/incidents', Icons.shield_rounded),
    MenuItem('Help & Feedback', '/support', Icons.support_agent_rounded),
    MenuItem('App Guide', '/guide', Icons.auto_stories_rounded),
  ]),
];

List<MenuItem> get allMenuItems => [for (final g in menuTree) ...g.items];
