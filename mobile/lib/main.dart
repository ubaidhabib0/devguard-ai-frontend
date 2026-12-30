import 'dart:async';
import 'dart:math' as math;
import 'dart:io' show Platform;

// The pinned Flutter SDK still supports the Material compatibility entrypoint.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'files.dart';

const navy = Color(0xff0a1220);
const panel = Color(0xff111e30);
const panelSoft = Color(0xff15263a);
const stroke = Color(0xff273c50);
const mint = Color(0xff64e6bd);
const muted = Color(0xff9eb1c7);
const ink = Color(0xffe9f1fc);
const orange = Color(0xffffbf76);
const coral = Color(0xffff8f9e);
const directDesktopBilling = bool.fromEnvironment('DEVGUARD_DIRECT_DESKTOP_BILLING');
bool get showDesktopBilling => directDesktopBilling && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
final billingPage = Uri.parse('https://devguard-ai-frontend-seven.vercel.app/#plans');

void main() => runApp(DevGuardApp());

class DevGuardApp extends StatelessWidget {
  DevGuardApp({super.key, DevGuardApi? api, this.files = const NativeFiles()}) : api = api ?? DevGuardApi();
  final DevGuardApi api;
  final NativeFiles files;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DevGuard-AI',
    builder: api.isStaging ? (context, child) => Column(children: [
      Material(color: orange, child: SafeArea(bottom: false, child: Container(
        key: const Key('staging-banner'), width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: const Text('STAGING — synthetic data only • Payments disabled',
          textAlign: TextAlign.center, style: TextStyle(color: navy, fontWeight: FontWeight.w800)),
      ))),
      Expanded(child: child ?? const SizedBox.shrink()),
    ]) : null,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: mint, onPrimary: navy, surface: panel,
        onSurface: ink, secondary: Color(0xff86b5ff), error: coral,
      ),
      scaffoldBackgroundColor: navy,
      dividerColor: stroke,
      textTheme: ThemeData.dark().textTheme.apply(bodyColor: ink, displayColor: ink),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: navy,
        labelStyle: const TextStyle(color: muted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: stroke)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: stroke)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48), backgroundColor: mint, foregroundColor: navy,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48), side: const BorderSide(color: stroke),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    ),
    home: Workspace(api: api, files: files),
  );
}

class DevGuardMark extends StatelessWidget {
  const DevGuardMark(this.size, {super.key});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    switch (Platform.operatingSystem) {
      'ios' => 'assets/ios.png',
      'macos' => 'assets/macos.png',
      'windows' => 'assets/windows.png',
      'linux' => 'assets/linux.png',
      _ => 'assets/devguard.png',
    }, width: size, height: size,
    excludeFromSemantics: true, filterQuality: FilterQuality.high,
  );
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const DevGuardMark(44),
      if (!compact) ...[
        const SizedBox(width: 12),
        const Flexible(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('DevGuard-AI', maxLines: 2, style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.5, fontSize: 17)),
          ],
        )),
      ],
    ],
  );
}

class Surface extends StatelessWidget {
  const Surface({super.key, required this.child, this.padding = 20, this.color = panel});
  final Widget child;
  final double padding;
  final Color color;
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: stroke),
      borderRadius: BorderRadius.circular(18),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.api, required this.files});
  final DevGuardApi api;
  final NativeFiles files;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  Json? profile;
  Json? summary;
  Json? billing;
  List<Json> payments = [];
  String? billingError;
  String? closureState;
  List<Json> reports = [];
  bool hasMore = false;
  bool loading = false;
  String? message;
  bool warning = false;
  int section = 0;
  String kind = 'github';
  String? filter;
  String? statusFilter;
  PickedArchive? archive;
  bool archiveConsent = false;
  Json? selected;
  bool authorized = false;
  bool reputation = false;
  int sessionEpoch = 0;
  Timer? poll;
  int pollCount = 0;
  final target = TextEditingController();
  DevGuardApi get api => widget.api;

  @override
  void dispose() {
    poll?.cancel();
    target.dispose();
    api.dispose();
    super.dispose();
  }

  Future<void> onLogin(Json value) async {
    if (!mounted) return;
    setState(() {
      profile = value; section = 0; message = null; selected = null;
    });
    await refresh();
  }

  void signOut() {
    poll?.cancel();
    api.clearSession();
    target.clear();
    sessionEpoch++;
    setState(() {
      profile = null; summary = null; reports = []; loading = false;
      billing = null; billingError = null; payments = []; closureState = null;
      selected = null; message = null; warning = false; authorized = false;
      reputation = false; section = 0; filter = null; statusFilter = null; kind = 'github'; hasMore = false;
      archive = null; archiveConsent = false;
    });
  }

  Future<void> revokeAll() async {
    if (loading || profile == null) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Sign out all devices?'),
      content: const Text('This revokes every DevGuard session on this account, including web and Shield sessions. You will need to sign in again.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(key: const Key('confirm-revoke'), onPressed: () => Navigator.pop(context, true), child: const Text('Sign out all')),
      ],
    ));
    if (!mounted || confirmed != true || loading || profile == null) return;
    final epoch = sessionEpoch;
    setState(() { loading = true; message = null; });
    try {
      await api.revokeAllSessions();
      if (mounted && epoch == sessionEpoch) signOut();
    } catch (error) {
      if (mounted && epoch == sessionEpoch) fail(error);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> changePassword() async {
    if (loading || profile == null) return;
    final epoch = sessionEpoch;
    final credentials = await showDialog<(String, String)>(
      context: context, builder: (_) => const PasswordChangeDialog(),
    );
    if (!mounted || credentials == null || epoch != sessionEpoch ||
        loading || profile == null) {
      return;
    }
    setState(() { loading = true; message = null; });
    try {
      await api.changePassword(credentials.$1, credentials.$2);
      if (!mounted || epoch != sessionEpoch) return;
      signOut();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password changed. Sign in again.')),
      );
    } catch (error) {
      if (mounted && epoch == sessionEpoch) fail(error);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> deleteAccount() async {
    if (loading || profile == null) return;
    final epoch = sessionEpoch;
    final credentials = await showDialog<(String, String)>(
      context: context, builder: (_) => const AccountDeletionDialog(),
    );
    if (!mounted || credentials == null || epoch != sessionEpoch ||
        loading || profile == null) {
      return;
    }
    setState(() { loading = true; message = null; });
    try {
      await api.deleteAccount(credentials.$1, credentials.$2);
      if (!mounted || epoch != sessionEpoch) return;
      signOut();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Account deleted.')),
      );
    } catch (error) {
      if (mounted && epoch == sessionEpoch) fail(error);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> openIdentity() async {
    if (loading || profile == null) return;
    final epoch = sessionEpoch;
    await showDialog<void>(context: context, barrierDismissible: false,
      builder: (_) => IdentityDialog(api: api));
    if (!mounted || epoch != sessionEpoch) return;
    if (!api.signedIn) {
      signOut();
    } else {
      await refreshAccount();
    }
  }

  Future<void> changeClosure(bool withdraw) async {
    if (loading || profile == null) return;
    final epoch = sessionEpoch;
    final confirmed = await showDialog<String>(context: context, builder: (_) =>
      ClosureRequestDialog(withdraw: withdraw));
    if (!mounted || confirmed == null || epoch != sessionEpoch ||
        loading || profile == null) {
      return;
    }
    setState(() { loading = true; message = null; });
    try {
      final row = await api.changeClosureRequest(confirmed, withdraw ? 'WITHDRAW' : 'REQUEST');
      if (!mounted || epoch != sessionEpoch) return;
      setState(() {
        closureState = string(row, 'status', 'unknown');
        warning = false;
        message = withdraw ? 'Closure request withdrawn.' : 'Closure request recorded for operator review.';
      });
    } catch (error) {
      if (mounted && epoch == sessionEpoch) fail(error);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> openBillingPage() async {
    if (!showDesktopBilling || api.isStaging || loading) return;
    try {
      final opened = await launchUrl(billingPage, mode: LaunchMode.externalApplication);
      if (!opened) throw const ApiFailure(0, 'Could not open the DevGuard web workspace.');
    } catch (_) {
      if (mounted && profile != null) {
        setState(() { warning = true; message = 'Could not open the DevGuard web workspace.'; });
      }
    }
  }

  Future<void> refreshAccount() async {
    if (loading || profile == null) return;
    final epoch = sessionEpoch;
    setState(() { loading = true; message = null; billingError = null; billing = null; payments = []; closureState = null; });
    try {
      final current = await api.profile();
      if (!mounted || epoch != sessionEpoch) return;
      setState(() => profile = current);
      final config = await api.billingConfiguration();
      if (!mounted || epoch != sessionEpoch) return;
      setState(() => billing = config);
      if (string(config, 'provider') == 'safepay') {
        final history = await api.billingHistory();
        if (mounted && epoch == sessionEpoch) setState(() => payments = objects(history['payments']));
      }
      try {
        final closure = await api.closureStatus();
        if (mounted && epoch == sessionEpoch) {
          setState(() => closureState = string(closure, 'status', 'unknown'));
        }
      } on ApiFailure catch (error) {
        if (mounted && epoch == sessionEpoch) {
          if (error.status == 401 && !api.signedIn) {
            signOut();
          } else {
            setState(() => closureState = 'unavailable');
          }
        }
      }
    } catch (error) {
      if (mounted && epoch == sessionEpoch) {
        if (error is ApiFailure && error.status == 401 && !api.signedIn) {
          signOut();
        } else {
          setState(() => billingError = 'Billing information could not be refreshed. Please try again.');
        }
      }
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  void fail(Object error) {
    if (error is ApiFailure && error.status == 401 && !api.signedIn) {
      signOut();
      return;
    }
    setState(() {
      warning = true;
      message = error is ApiFailure ? error.message : 'An unexpected error occurred. Please retry.';
    });
  }

  Future<void> refresh({bool more = false, bool quiet = false}) async {
    if (loading || profile == null) return;
    if (!quiet) pollCount = 0;
    final epoch = sessionEpoch;
    setState(() { loading = true; if (!quiet) message = null; });
    try {
      final current = await api.profile();
      final overview = await api.overview();
      final history = await api.history(offset: more ? reports.length : 0, kind: filter, status: statusFilter);
      Json? detail;
      if (selected != null) detail = await api.assessment(string(selected!, 'id'));
      if (!mounted || epoch != sessionEpoch) return;
      setState(() {
        profile = current;
        summary = overview;
        reports = more ? [...reports, ...objects(history['items'])] : objects(history['items']);
        hasMore = history['has_more'] == true;
        if (detail != null) selected = detail;
      });
      schedulePoll();
    } catch (e) {
      if (mounted && epoch == sessionEpoch) fail(e);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  void schedulePoll() {
    poll?.cancel();
    final status = selected == null ? '' : string(selected!, 'status');
    if ((status == 'pending' || status == 'processing') && pollCount < 18) {
      poll = Timer(const Duration(seconds: 5), pollDetail);
    }
  }

  Future<void> pollDetail() async {
    if (!mounted || profile == null || section != 2 || selected == null || loading) return;
    final id = string(selected!, 'id');
    final epoch = sessionEpoch;
    pollCount++;
    try {
      final detail = await api.assessment(id);
      if (!mounted || epoch != sessionEpoch || section != 2 ||
          selected == null || string(selected!, 'id') != id) {
        return;
      }
      setState(() => selected = detail);
      schedulePoll();
    } catch (e) {
      if (mounted && epoch == sessionEpoch && section == 2 &&
          selected != null && string(selected!, 'id') == id) {
        fail(e);
      }
    }
  }

  Future<void> chooseArchive() async {
    if (loading) return;
    final epoch = sessionEpoch;
    setState(() { loading = true; message = null; archive = null; archiveConsent = false; });
    try {
      final choice = await widget.files.pickArchive();
      if (mounted && epoch == sessionEpoch) setState(() => archive = choice);
    } catch (e) {
      if (mounted && epoch == sessionEpoch) fail(e);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> exportPdf() async {
    if (loading || selected == null || string(selected!, 'status') != 'completed') return;
    final epoch = sessionEpoch;
    final id = string(selected!, 'id');
    setState(() { loading = true; message = null; });
    try {
      final bytes = await api.reportPdf(id);
      if (!mounted || epoch != sessionEpoch) return;
      final saved = await widget.files.saveReport(id, bytes);
      if (mounted && epoch == sessionEpoch && saved) {
        setState(() { message = 'PDF report saved.'; warning = false; });
      }
    } catch (e) {
      if (mounted && epoch == sessionEpoch) fail(e);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> submit() async {
    if (loading || (kind == 'zip' && (archive == null || !archiveConsent))) return;
    final epoch = sessionEpoch;
    setState(() { loading = true; message = null; });
    try {
      final job = kind == 'zip'
        ? await api.submitArchive(archive!.name, archive!.bytes)
        : await api.submit(
            kind: kind, url: target.text, authorized: authorized, reputation: reputation,
          );
      if (!mounted || epoch != sessionEpoch) return;
      setState(() {
        selected = job; pollCount = 0; section = 2; message = 'Assessment queued. You can track its progress here.';
        warning = false; filter = null; statusFilter = null; authorized = false; reputation = false; archive = null; archiveConsent = false;
      });
      target.clear();
      schedulePoll();
    } catch (e) {
      if (mounted && epoch == sessionEpoch) fail(e);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  Future<void> openReport(Json report) async {
    if (loading) return;
    final epoch = sessionEpoch;
    setState(() { loading = true; message = null; section = 2; selected = report; pollCount = 0; });
    try {
      final full = await api.assessment(string(report, 'id'));
      if (!mounted || epoch != sessionEpoch) return;
      setState(() => selected = full);
      schedulePoll();
    } catch (e) {
      if (mounted && epoch == sessionEpoch) fail(e);
    } finally {
      if (mounted && epoch == sessionEpoch) setState(() => loading = false);
    }
  }

  void openStatus(String? status) {
    if (loading) return;
    poll?.cancel();
    setState(() {
      section = 2; filter = null; statusFilter = status;
      selected = null; message = null; reports = []; hasMore = false;
    });
    refresh();
  }

  void navigate(int index) {
    if (loading) return;
    poll?.cancel();
    setState(() { section = index; message = null; if (index == 2) selected = null;
      if (index != 1) { archive = null; archiveConsent = false; }
    });
    if (index == 0 || index == 2) refresh();
    if (index == 3) refreshAccount();
  }

  @override
  Widget build(BuildContext context) {
    if (profile == null) return LoginScreen(api: api, onLogin: onLogin);
    return LayoutBuilder(builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 900 && constraints.maxHeight >= 500;
      return Scaffold(
        appBar: desktop ? null : AppBar(
          backgroundColor: navy, titleSpacing: 16,
          title: const Brand(), actions: [
            IconButton(onPressed: loading ? null : () => section == 3 ? refreshAccount() : refresh(), tooltip: 'Refresh', icon: const Icon(Icons.refresh)),
          ],
        ),
        bottomNavigationBar: desktop ? null : NavigationBar(
          selectedIndex: section, onDestinationSelected: navigate,
          backgroundColor: panel, indicatorColor: panelSoft,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.space_dashboard_outlined), label: 'Overview'),
            NavigationDestination(icon: Icon(Icons.radar), label: 'Scan'),
            NavigationDestination(icon: Icon(Icons.fact_check_outlined), label: 'Reports'),
            NavigationDestination(icon: Icon(Icons.person_outline), label: 'Account'),
          ],
        ),
        body: SafeArea(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (desktop) sidebar(),
          Expanded(child: Column(children: [
            if (desktop) topbar(),
            if (loading) const LinearProgressIndicator(minHeight: 2, color: mint, backgroundColor: panel),
            Expanded(child: SingleChildScrollView(
              key: PageStorageKey(section),
              padding: EdgeInsets.all(desktop ? 28 : 16),
              child: Center(child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1150),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (message != null) ...[
                    Surface(color: panelSoft, padding: 14, child: Row(children: [
                      Icon(warning ? Icons.info_outline : Icons.check_circle_outline, color: warning ? orange : mint),
                      const SizedBox(width: 12),
                      Expanded(child: Text(message!)),
                      IconButton(onPressed: () => setState(() => message = null), icon: const Icon(Icons.close)),
                    ])),
                    const SizedBox(height: 16),
                  ],
                  switch (section) { 0 => dashboard(), 1 => scanner(), 2 => selected == null ? reportList() : reportDetail(), _ => account() },
                ]),
              )),
            )),
          ])),
        ])),
      );
    });
  }

  Widget sidebar() => Container(
    width: 235, padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
    decoration: const BoxDecoration(color: panel, border: Border(right: BorderSide(color: stroke))),
    child: Material(color: Colors.transparent, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Brand(), const SizedBox(height: 44),
      for (final (i, icon, label) in [
        (0, Icons.space_dashboard_outlined, 'Overview'),
        (1, Icons.radar, 'New assessment'),
        (2, Icons.fact_check_outlined, 'Reports'),
        (3, Icons.person_outline, 'Account'),
      ]) Padding(padding: const EdgeInsets.only(bottom: 6), child: ListTile(
        selected: section == i,
        selectedTileColor: panelSoft,
        selectedColor: mint,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Icon(icon), title: Text(label), onTap: () => navigate(i),
      )),
      const Spacer(),
      const Divider(),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 5),
        leading: const CircleAvatar(backgroundColor: panelSoft, child: Icon(Icons.person, color: mint)),
        title: Text(string(profile!, 'name', 'Account'), overflow: TextOverflow.ellipsis),
        subtitle: Text(string(profile!, 'subscription_tier', 'free').toUpperCase(), style: const TextStyle(color: muted, fontSize: 11)),
        trailing: IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign out on this device', onPressed: signOut),
      ),
    ])),
  );

  Widget topbar() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: stroke))),
    child: Row(children: [
      Text(['Overview', 'New assessment', 'Reports', 'Account'][section],
        style: const TextStyle(color: muted, fontWeight: FontWeight.w600)),
      const Spacer(),
      const Icon(Icons.cloud_outlined, color: mint, size: 18),
      const SizedBox(width: 6), const Text('DevGuard workspace', style: TextStyle(color: muted)),
      const SizedBox(width: 12),
      IconButton(onPressed: loading ? null : () => section == 3 ? refreshAccount() : refresh(), tooltip: 'Refresh', icon: const Icon(Icons.refresh)),
    ]),
  );

  Widget heading(String title, String subtitle) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: const TextStyle(fontSize: 29, fontWeight: FontWeight.w800, height: 1.12)),
    const SizedBox(height: 7),
    Text(subtitle, style: const TextStyle(color: muted, height: 1.45)),
    const SizedBox(height: 22),
  ]);

  Widget dashboard() {
    final data = summary;
    final used = integer(profile!, 'scans_used');
    final limit = integer(profile!, 'scan_limit');
    final recent = objects(data?['recent']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      heading('Security workspace', 'Welcome, ${string(profile!, 'name', 'Engineer')}. Manage your authorized assessments.'),
      Surface(color: panelSoft, child: LayoutBuilder(builder: (context, constraints) {
        final words = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Project security & quality', style: TextStyle(color: mint, fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          const Text('Know what needs your attention.', style: TextStyle(fontSize: 26, height: 1.12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          const Text('Analyze repository source, authorized websites, and suspicious links. Review evidence and recommended fixes in one place.',
            style: TextStyle(color: muted, height: 1.5)),
          const SizedBox(height: 18),
          FilledButton.icon(key: const Key('new-assessment'), onPressed: loading ? null : () => navigate(1), icon: const Icon(Icons.add), label: const Text('New assessment')),
        ]);
        return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: words),
          if (constraints.maxWidth >= 570) ...[
            const SizedBox(width: 30),
            Container(width: 145, height: 145,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: mint.withValues(alpha: .45), width: 2)),
              child: Center(child: Container(width: 104, height: 104,
                decoration: BoxDecoration(shape: BoxShape.circle, color: mint.withValues(alpha: .12)),
                child: const DevGuardMark(72),
              )),
            ),
          ],
        ]);
      })),
      const SizedBox(height: 20),
      LayoutBuilder(builder: (context, c) {
        final n = c.maxWidth >= 800 ? 4 : (c.maxWidth >= 360 ? 2 : 1);
        const entries = [
          ('total', 'Assessments', Icons.fact_check_outlined, ink),
          ('completed', 'Completed', Icons.check_circle_outline, mint),
          ('processing', 'Processing', Icons.pending_outlined, orange),
          ('failed', 'Failed', Icons.error_outline, coral),
        ];
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final e in entries) SizedBox(
            width: (c.maxWidth - 12 * (n - 1)) / n,
            child: Surface(padding: 0, child: InkWell(
              onTap: loading || data == null ? null : () => openStatus(e.$1 == 'total' ? null : e.$1),
              child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(e.$3, color: e.$4), const SizedBox(height: 10),
                Text(data == null ? '—' : '${integer(data, e.$1)}', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, color: e.$4)),
                const SizedBox(height: 4), Text(e.$2, style: const TextStyle(color: muted)),
              ])),
            )),
          ),
        ]);
      }),
      const SizedBox(height: 20),
      assessmentBreakdown(data),
      const SizedBox(height: 20),
      Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Scan allowance', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          Text('$used / $limit', style: const TextStyle(color: mint, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 12),
        LinearProgressIndicator(value: limit > 0 ? (used / limit).clamp(0.0, 1.0).toDouble() : 0, color: mint, backgroundColor: stroke),
        const SizedBox(height: 10),
        Text('${math.max(0, limit - used)} assessments remaining in your current allowance.', style: const TextStyle(color: muted)),
      ])),
      const SizedBox(height: 25),
      Row(children: [
        const Expanded(child: Text('Recent assessments', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
        TextButton(onPressed: loading ? null : () => navigate(2), child: const Text('View reports')),
      ]),
      if (recent.isEmpty) const Surface(child: Text('No recent assessments. Start a new scan to generate a report.'))
      else for (final report in recent) ...[reportCard(report), const SizedBox(height: 9)],
    ]);
  }

  Widget assessmentBreakdown(Json? data) {
    final values = [
      ('completed', 'Completed', mint),
      ('processing', 'Processing', orange),
      ('pending', 'Queued', const Color(0xff86b5ff)),
      ('failed', 'Failed', coral),
    ];
    final counts = values.map((entry) => math.max(0, integer(data ?? {}, entry.$1))).toList();
    final total = counts.fold<int>(0, (sum, value) => sum + value);
    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Assessment breakdown', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text(data == null ? 'Awaiting assessment data.' : total == 0 ? 'No assessments yet.' : '${counts.first} of $total assessments completed.',
        style: const TextStyle(color: muted)),
      const SizedBox(height: 14),
      Semantics(
        label: data == null ? 'No assessment data' : values.indexed.map((e) => '${e.$2.$2}: ${counts[e.$1]}').join(', '),
        child: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(height: 14,
          child: total == 0 ? const ColoredBox(color: stroke) : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (index, entry) in values.indexed)
              if (counts[index] > 0) Expanded(flex: counts[index], child: ColoredBox(color: entry.$3)),
          ]),
        )),
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (index, entry) in values.indexed)
          ActionChip(
            key: Key('breakdown-${entry.$1}'),
            onPressed: loading || data == null ? null : () => openStatus(entry.$1),
            avatar: Icon(Icons.circle, color: entry.$3, size: 12),
            label: Text('${entry.$2} ${counts[index]}'),
          ),
      ]),
    ]));
  }

  Widget scanner() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    heading('New assessment', 'Choose an assessment type, then submit the target to your DevGuard backend.'),
    LayoutBuilder(builder: (context, c) {
      final n = c.maxWidth >= 650 ? 2 : 1;
      return Wrap(spacing: 12, runSpacing: 12, children: [
        for (final (key, label, desc, icon) in [
          ('github', 'Repository', 'Source code, dependencies and quality checks', Icons.code),
          ('zip', 'Project ZIP', 'Assess a local source archive up to 15 MiB', Icons.folder_zip_outlined),
          ('website', 'Website', 'Transport, redirects and security headers', Icons.language),
          ('phishing', 'Threat screening', 'Suspicious URL signals; no guarantee of safety', Icons.shield_outlined),
        ]) SizedBox(width: (c.maxWidth - 12 * (n - 1)) / n, child: Semantics(
          selected: kind == key, button: true,
          child: Surface(color: kind == key ? panelSoft : panel, padding: 0, child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: loading ? null : () => setState(() {
              kind = key; authorized = false; reputation = false; archive = null; archiveConsent = false; target.clear();
            }),
            child: Padding(padding: const EdgeInsets.all(20), child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: kind == key ? mint : muted, size: 26), const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                    if (kind == key) const Icon(Icons.check_circle, color: mint, size: 18),
                  ]),
                  const SizedBox(height: 6), Text(desc, style: const TextStyle(color: muted, fontSize: 13)),
                ])),
              ],
            )),
          )),
        )),
      ]);
    }),
    const SizedBox(height: 18),
    Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(kind == 'zip' ? 'Project archive' : kind == 'github' ? 'Repository URL' : 'Target URL', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      if (kind == 'zip') ...[
        const Text('Choose a nonempty ZIP file (maximum 15 MiB). Remove credentials, secrets and personal data before uploading.', style: TextStyle(color: muted)),
        const SizedBox(height: 12),
        OutlinedButton.icon(key: const Key('choose-archive'), onPressed: loading ? null : chooseArchive,
          icon: const Icon(Icons.folder_open), label: const Text('Choose ZIP')),
        if (archive != null) ...[
          const SizedBox(height: 12),
          Text(archive!.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${(archive!.bytes.length / 1024).toStringAsFixed(1)} KiB', style: const TextStyle(color: muted)),
        ],
        CheckboxListTile(key: const Key('archive-consent'), contentPadding: EdgeInsets.zero, value: archiveConsent,
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: loading || archive == null ? null : (v) => setState(() => archiveConsent = v ?? false),
          title: const Text('I may upload and assess this source code.'),
          subtitle: const Text('The archive will be submitted to the DevGuard server only when you start the assessment.'),
        ),
      ] else TextField(key: const Key('target'), controller: target, enabled: !loading, keyboardType: TextInputType.url,
        autocorrect: false, maxLength: 2048,
        decoration: InputDecoration(hintText: kind == 'github' ? 'https://github.com/owner/repository' : 'https://example.org', prefixIcon: const Icon(Icons.link))),
      if (kind == 'website') CheckboxListTile(
        contentPadding: EdgeInsets.zero, value: authorized, controlAffinity: ListTileControlAffinity.leading,
        onChanged: loading ? null : (v) => setState(() => authorized = v ?? false),
        title: const Text('I am authorized to assess this website.'),
        subtitle: const Text('Only test systems you own or have explicit permission to test.'),
      ),
      if (kind == 'phishing') ...[
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Optional reputation check'),
          subtitle: const Text('With consent, an eligible full URL may be sent to the configured reputation provider.'),
          value: reputation, onChanged: loading ? null : (v) => setState(() => reputation = v)),
        Text(api.isStaging
            ? 'DevGuard staging uses Shield AI for URL screening. Use synthetic URLs only.'
            : 'DevGuard checks the URL through your configured assessment server.',
          style: const TextStyle(color: muted)),
      ],
      const SizedBox(height: 14),
      FilledButton.icon(key: const Key('start-assessment'), onPressed: loading || (kind == 'website' && !authorized) ||
          (kind == 'zip' && (archive == null || !archiveConsent)) ? null : submit,
        icon: const Icon(Icons.radar), label: const Text('Start assessment')),
    ])),
  ]);

  Widget reportList() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    heading('Assessment reports', 'Review your own completed, active and failed assessments.'),
    Wrap(spacing: 8, runSpacing: 6, children: [
      for (final (key, label) in <(String?, String)>[
        (null, 'All'), ('github', 'Repository'), ('website', 'Website'), ('phishing', 'Threat'), ('zip', 'ZIP'),
      ]) FilterChip(label: Text(label), selected: filter == key,
        onSelected: loading ? null : (_) { setState(() { filter = key; reports = []; hasMore = false; }); refresh(); }),
    ]),
    const SizedBox(height: 8),
    Wrap(spacing: 8, runSpacing: 6, children: [
      for (final (key, label) in <(String?, String)>[
        (null, 'Any status'), ('completed', 'Completed'), ('pending', 'Queued'), ('processing', 'Processing'), ('failed', 'Failed'),
      ]) FilterChip(label: Text(label), selected: statusFilter == key,
        onSelected: loading ? null : (_) { setState(() { statusFilter = key; reports = []; hasMore = false; }); refresh(); }),
    ]),
    const SizedBox(height: 15),
    if (reports.isEmpty) const Surface(child: Text('No reports match this filter.'))
    else for (final report in reports) ...[reportCard(report), const SizedBox(height: 10)],
    if (hasMore) OutlinedButton(onPressed: loading ? null : () => refresh(more: true), child: const Text('Load more')),
  ]);

  Color statusColor(String status) => switch (status) {
    'completed' => mint, 'failed' => coral, 'processing' => orange, _ => muted,
  };

  Widget reportCard(Json report) {
    final status = string(report, 'status', 'unknown');
    return Surface(padding: 0, child: InkWell(onTap: loading ? null : () => openReport(report),
      child: Padding(padding: const EdgeInsets.all(15), child: Row(children: [
        Container(width: 44, height: 44, decoration: BoxDecoration(color: panelSoft, borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.article_outlined, color: mint)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(string(report, 'project_name', 'Assessment'), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(string(report, 'source_type').toUpperCase(), style: const TextStyle(color: muted, fontSize: 12)),
        ])),
        Text(status, style: TextStyle(color: statusColor(status), fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(width: 8), const Icon(Icons.chevron_right, color: muted),
      ])),
    ));
  }

  Widget reportDetail() {
    final report = selected!;
    final status = string(report, 'status');
    final result = report['results'] is Json ? object(report['results']) : <String, dynamic>{};
    final findings = objects(result['findings']);
    final score = result['score'];
    final verdict = string(result, 'verdict');
    final rep = result['reputation'] is Json ? object(result['reputation']) : <String, dynamic>{};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextButton.icon(onPressed: loading ? null : () { poll?.cancel(); setState(() => selected = null); refresh(); },
        icon: const Icon(Icons.arrow_back), label: const Text('All reports')),
      const SizedBox(height: 10),
      heading(string(report, 'project_name', 'Assessment'), string(report, 'source_type').toUpperCase()),
      Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(status.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w800, color: statusColor(status)))),
          OutlinedButton.icon(onPressed: loading ? null : () => refresh(), icon: const Icon(Icons.refresh), label: const Text('Refresh')),
        ]),
        const SizedBox(height: 15),
        LinearProgressIndicator(value: (integer(report, 'progress') / 100).clamp(0.0, 1.0).toDouble(), backgroundColor: stroke, color: statusColor(status)),
        const SizedBox(height: 10),
        if (status == 'failed') Text(string(report, 'error_message', 'The assessment did not complete.'), style: const TextStyle(color: coral)),
        if (status == 'pending' || status == 'processing') const Text('This screen checks progress for a limited time. Use Refresh to check again.', style: TextStyle(color: muted)),
        if (status == 'completed') ...[
          if (verdict.isNotEmpty) Text(verdict, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          if (score is num) Text('Assessment score: $score / 100', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          if (rep.isNotEmpty) ...[
            const SizedBox(height: 8), Text('Reputation status: ${string(rep, 'status', 'unknown')}', style: const TextStyle(color: muted)),
          ],
          const SizedBox(height: 8),
          const Text('Results show observed signals and are not a guarantee of security.', style: TextStyle(color: muted)),
          const SizedBox(height: 16),
          OutlinedButton.icon(key: const Key('export-pdf'), onPressed: loading ? null : exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Save PDF report')),
        ],
      ])),
      if (status == 'completed') ...[
        const SizedBox(height: 22),
        Text('Findings (${findings.length})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
        const SizedBox(height: 12),
        if (findings.isEmpty) const Surface(child: Text('No findings were returned for this assessment.')),
        for (final finding in findings) ...[
          findingCard(finding), const SizedBox(height: 10),
        ],
        if (result['notes'] is List) ...[
          const SizedBox(height: 12),
          const Text('Scope & limitations', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
          const SizedBox(height: 10),
          Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final note in (result['notes'] as List).whereType<String>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(note, style: const TextStyle(color: muted))),
          ])),
        ],
      ],
    ]);
  }

  Widget findingCard(Json finding) {
    final level = string(finding, 'severity', 'info');
    final color = switch (level) { 'high' => coral, 'medium' => orange, 'low' => mint, _ => muted };
    return Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(level.toUpperCase(), style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
      const SizedBox(height: 6), Text(string(finding, 'title', 'Finding'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      if (string(finding, 'location').isNotEmpty) ...[const SizedBox(height: 5), Text(string(finding, 'location'), style: const TextStyle(color: muted))],
      if (string(finding, 'evidence').isNotEmpty) ...[const SizedBox(height: 8), SelectableText(string(finding, 'evidence'), style: const TextStyle(color: muted))],
      if (string(finding, 'recommendation').isNotEmpty) ...[const SizedBox(height: 12), Text(string(finding, 'recommendation'))],
    ]));
  }

  String displayDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return 'Not available';
    final local = date.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-${local.day.toString().padLeft(2, '0')}';
  }

  String paymentAmount(Json entry) {
    final currency = string(entry, 'currency').toUpperCase();
    final amount = entry['unit_amount'];
    // The existing Safepay catalog and history use USD minor units.
    if (currency != 'USD' || amount is! int || amount < 0) return 'Amount unavailable';
    return 'USD ${(amount / 100).toStringAsFixed(2)}';
  }

  Widget account() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    heading('Account', 'Your DevGuard identity and subscription information.'),
    Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const CircleAvatar(radius: 30, backgroundColor: panelSoft, child: Icon(Icons.person_outline, size: 33, color: mint)),
      const SizedBox(height: 12),
      Text(string(profile!, 'name'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      Text(string(profile!, 'email'), style: const TextStyle(color: muted)),
      const SizedBox(height: 18),
      const Divider(), const SizedBox(height: 8),
      Text('Plan: ${string(profile!, 'subscription_tier', 'free').toUpperCase()}', style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text('Assessment allowance: ${integer(profile!, 'scans_used')} / ${integer(profile!, 'scan_limit')}'),
      Text('Allowance resets: ${displayDate(string(profile!, 'quota_resets_at'))}', style: const TextStyle(color: muted)),
      if (string(profile!, 'pro_until').isNotEmpty)
        Text('Pro access through: ${displayDate(string(profile!, 'pro_until'))}', style: const TextStyle(color: muted)),
    ])),
    const SizedBox(height: 18),
    Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Billing & subscription', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      if (billingError != null) Text(billingError!, style: const TextStyle(color: orange))
      else if (billing == null) Text(loading ? 'Loading subscription information…' : 'Billing information unavailable.', style: const TextStyle(color: muted))
      else ...[
        Text('Provider: ${string(billing!, 'provider_name', 'Payments')}'),
        Text(switch (string(billing!, 'mode')) {
          'test' => 'Sandbox payments only — no live charges.',
          'live' => billing!['billing_enabled'] == true ? 'Live billing configured.' : 'Live checkout unavailable.',
          _ => 'Billing has not been configured.',
        }, style: const TextStyle(color: muted)),
        if (string(billing!, 'provider') == 'safepay' && billingError == null) ...[
          const SizedBox(height: 14),
          const Text('Recent recorded payments', style: TextStyle(fontWeight: FontWeight.w700)),
          if (payments.isEmpty) Text(loading ? 'Loading payments…' : 'No recorded payments.', style: const TextStyle(color: muted)),
          for (final payment in payments) ...[
            const Divider(),
            Row(children: [
              Expanded(child: Text(displayDate(string(payment, 'paid_at')), style: const TextStyle(color: muted))),
              Text(paymentAmount(payment), style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ],
        ],
      ],
      const SizedBox(height: 12),
      if (api.isStaging) const Text('Payments are disabled in staging.', style: TextStyle(color: muted))
      else if (showDesktopBilling) ...[
        const Text('Manage your account in the official web workspace. The browser requires its own sign-in.', style: TextStyle(color: muted)),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: loading ? null : openBillingPage, icon: const Icon(Icons.open_in_new), label: const Text('Open billing workspace')),
      ] else const Text('This mobile or store build displays subscription information only. Purchases are not available in the app.', style: TextStyle(color: muted)),
      TextButton.icon(onPressed: loading ? null : refreshAccount, icon: const Icon(Icons.refresh), label: const Text('Refresh billing')),
    ])),
    const SizedBox(height: 18),
    Surface(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Session security', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      OutlinedButton.icon(onPressed: loading ? null : signOut, icon: const Icon(Icons.logout), label: const Text('Sign out on this device')),
      const SizedBox(height: 8),
      const Text('Clears this app’s in-memory token.', style: TextStyle(color: muted, fontSize: 12)),
      const SizedBox(height: 16),
      OutlinedButton.icon(key: const Key('revoke-all'), onPressed: loading ? null : revokeAll, icon: const Icon(Icons.devices), label: const Text('Sign out all devices')),
      const SizedBox(height: 8),
      const Text('Revokes copied tokens and all sessions when the server endpoint is enabled.', style: TextStyle(color: muted, fontSize: 12)),
      const SizedBox(height: 16),
      OutlinedButton.icon(key: const Key('change-password'), onPressed: loading ? null : changePassword, icon: const Icon(Icons.lock_outline), label: const Text('Change password')),
      const SizedBox(height: 8),
      const Text('Requires your current password and signs out all devices.', style: TextStyle(color: muted, fontSize: 12)),
      const SizedBox(height: 18),
      const Divider(),
      const SizedBox(height: 8),
      OutlinedButton.icon(key: const Key('identity-security'), onPressed: loading ? null : openIdentity,
        icon: const Icon(Icons.verified_user_outlined), label: const Text('Email verification & two-factor authentication')),
      const SizedBox(height: 12),
      const Text('Account deletion', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const Text('Permanently deletes an eligible unbilled account and its server-side assessments. Billing-linked accounts require operator review.', style: TextStyle(color: muted)),
      const SizedBox(height: 10),
      OutlinedButton.icon(key: const Key('delete-account'), onPressed: loading ? null : deleteAccount,
        icon: const Icon(Icons.delete_outline, color: coral), label: const Text('Delete account', style: TextStyle(color: coral))),
      const SizedBox(height: 18),
      const Text('Reviewed account closure', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Text(switch (closureState) {
        'pending' => 'Request pending operator review.',
        'in_review' => 'Operator reviewing your request.',
        'withdrawn' => 'Request withdrawn.',
        'resolved' => 'Operator marked the review complete. This does not itself confirm account deletion.',
        'unavailable' => 'Closure requests are currently unavailable.',
        'none' => 'No closure request yet.',
        _ => 'Refresh account to check request status.',
      }, key: const Key('closure-status'), style: const TextStyle(color: muted)),
      const SizedBox(height: 10),
      if (closureState != 'pending' && closureState != 'in_review')
        OutlinedButton.icon(key: const Key('request-closure'), onPressed: loading || closureState == 'unavailable' ? null : () => changeClosure(false),
          icon: const Icon(Icons.support_agent), label: const Text('Request reviewed closure')),
      if (closureState == 'pending')
        OutlinedButton.icon(key: const Key('withdraw-closure'), onPressed: loading ? null : () => changeClosure(true),
          icon: const Icon(Icons.undo), label: const Text('Withdraw request')),
      const Text('This request does not automatically cancel subscriptions, charge money or erase billing records.', style: TextStyle(color: muted, fontSize: 12)),

    ])),
  ]);
}

class PasswordChangeDialog extends StatefulWidget {
  const PasswordChangeDialog({super.key});
  @override
  State<PasswordChangeDialog> createState() => _PasswordChangeDialogState();
}

class _PasswordChangeDialogState extends State<PasswordChangeDialog> {
  final current = TextEditingController();
  final replacement = TextEditingController();
  final confirmation = TextEditingController();
  String? error;

  @override
  void dispose() {
    current.dispose();
    replacement.dispose();
    confirmation.dispose();
    super.dispose();
  }

  void submit() {
    if (current.text.isEmpty || !validNewPassword(replacement.text) ||
        current.text == replacement.text || replacement.text != confirmation.text) {
      setState(() => error = 'Enter your current password and matching, different new passwords that meet the rules.');
      return;
    }
    Navigator.pop(context, (current.text, replacement.text));
  }

  Widget field(String label, TextEditingController controller, Key key) =>
      Padding(padding: const EdgeInsets.only(top: 12), child: TextField(
        key: key, controller: controller, obscureText: true,
        autocorrect: false, enableSuggestions: false,
        inputFormatters: [LengthLimitingTextInputFormatter(128)],
        decoration: InputDecoration(labelText: label),
      ));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change password'),
    scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('All devices will sign out after a successful change.'),
      field('Current password', current, const Key('current-password')),
      const Text(passwordHint, style: TextStyle(color: muted)),
      field('New password', replacement, const Key('new-password')),
      field('Confirm new password', confirmation, const Key('confirm-password')),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: coral))),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('submit-password-change'), onPressed: submit, child: const Text('Change password')),
    ],
  );
}

class AccountDeletionDialog extends StatefulWidget {
  const AccountDeletionDialog({super.key});
  @override
  State<AccountDeletionDialog> createState() => _AccountDeletionDialogState();
}

class _AccountDeletionDialogState extends State<AccountDeletionDialog> {
  final password = TextEditingController();
  final confirmation = TextEditingController();

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Permanently delete account?'),
    scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Your account and server-side reports will be removed if eligible. Download any reports you need first. Saved local files are not deleted. This cannot be undone.'),
      const SizedBox(height: 16),
      TextField(key: const Key('delete-password'), controller: password, obscureText: true,
        autocorrect: false, enableSuggestions: false,
        inputFormatters: [LengthLimitingTextInputFormatter(128)],
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Current password')),
      const SizedBox(height: 12),
      TextField(key: const Key('delete-confirmation'), controller: confirmation,
        autocorrect: false, enableSuggestions: false,
        inputFormatters: [LengthLimitingTextInputFormatter(6)],
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Type DELETE to confirm')),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('submit-account-deletion'),
        style: FilledButton.styleFrom(backgroundColor: coral),
        onPressed: password.text.isNotEmpty && confirmation.text == 'DELETE'
          ? () => Navigator.pop(context, (password.text, confirmation.text)) : null,
        child: const Text('Permanently delete')),
    ],
  );
}

class ClosureRequestDialog extends StatefulWidget {
  const ClosureRequestDialog({super.key, required this.withdraw});
  final bool withdraw;
  @override
  State<ClosureRequestDialog> createState() => _ClosureRequestDialogState();
}

class _ClosureRequestDialogState extends State<ClosureRequestDialog> {
  final password = TextEditingController();
  final confirmation = TextEditingController();
  String get word => widget.withdraw ? 'WITHDRAW' : 'REQUEST';

  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.withdraw ? 'Withdraw closure request?' : 'Request account closure?'),
    scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      Text(widget.withdraw ? 'Only pending requests can be withdrawn.' :
        'An operator will review this request. Your account and billing stay unchanged until the approved closure process is completed.'),
      const SizedBox(height: 14),
      TextField(key: const Key('closure-password'), controller: password, obscureText: true,
        autocorrect: false, enableSuggestions: false,
        inputFormatters: [LengthLimitingTextInputFormatter(128)],
        onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Current password')),
      const SizedBox(height: 12),
      TextField(key: const Key('closure-confirmation'), controller: confirmation,
        autocorrect: false, enableSuggestions: false,
        inputFormatters: [LengthLimitingTextInputFormatter(8)],
        onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'Type $word')),
    ]),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('submit-closure'), onPressed: password.text.isNotEmpty && confirmation.text == word
        ? () => Navigator.pop(context, password.text) : null, child: Text(widget.withdraw ? 'Withdraw' : 'Request review')),
    ],
  );
}

class IdentityDialog extends StatefulWidget {
  const IdentityDialog({super.key, required this.api});
  final DevGuardApi api;
  @override
  State<IdentityDialog> createState() => _IdentityDialogState();
}

class _IdentityDialogState extends State<IdentityDialog> {
  Json? status;
  String? error;
  String? message;
  String? secret;
  List<String> backup = [];
  bool emailRequested = false;
  bool busy = false;
  final emailCode = TextEditingController();
  final password = TextEditingController();
  final factor = TextEditingController();

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    emailCode.dispose(); password.dispose(); factor.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() { busy = true; error = null; message = null; });
    try {
      await task();
    } catch (e) {
      if (mounted) setState(() => error = e is ApiFailure ? e.message : 'Security settings could not be updated.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() => run(() async {
    final result = await widget.api.identityStatus();
    if (mounted) setState(() => status = result);
  });

  Widget field(String label, TextEditingController controller, String key, int max, {bool obscure = true}) =>
    Padding(padding: const EdgeInsets.only(top: 10), child: TextField(
      key: Key(key), controller: controller, obscureText: obscure, enabled: !busy,
      autocorrect: false, enableSuggestions: false, inputFormatters: [LengthLimitingTextInputFormatter(max)],
      decoration: InputDecoration(labelText: label)));

  @override
  Widget build(BuildContext context) {
    final verified = status?['email_verified'] == true;
    final enabled = status?['mfa_enabled'] == true;
    final enrollment = status?['mfa_enrollment_available'] == true;
    return AlertDialog(
      title: const Text('Account security'),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (busy) const LinearProgressIndicator(),
        if (backup.isNotEmpty) ...[
          const Text('Authenticator enabled. Save these single-use backup codes privately before continuing. You must sign in again.'),
          const SizedBox(height: 12),
          SelectableText(backup.join('\n'), key: const Key('mfa-backup-codes')),
          const Text('The codes are only displayed once.', style: TextStyle(color: muted)),
        ] else if (status != null && widget.api.signedIn) ...[
          Text(verified ? 'Email verified' : 'Email not verified', style: const TextStyle(fontWeight: FontWeight.bold)),
          if (!verified && status?['email_verification_available'] == true) ...[
            TextButton(key: const Key('send-verification'), onPressed: busy ? null : () => run(() async {
              await widget.api.startEmailVerification();
              if (mounted) setState(() { emailRequested = true; message = 'If eligible, check your email for the verification code.'; });
            }), child: const Text('Send verification code')),
            if (emailRequested) ...[
              field('Email verification code', emailCode, 'email-verification-code', 43),
              FilledButton(key: const Key('verify-email'), onPressed: busy ? null : () => run(() async {
                await widget.api.finishEmailVerification(emailCode.text.trim());
                final result = await widget.api.identityStatus();
                if (mounted) setState(() { status = result; emailCode.clear(); emailRequested = false; message = 'Email verified.'; });
              }), child: const Text('Verify email')),
            ],
          ] else if (!verified) const Text('Email delivery is not configured.', style: TextStyle(color: muted)),
          const Divider(height: 30),
          Text(enabled ? 'Authenticator enabled' : 'Authenticator not enabled', style: const TextStyle(fontWeight: FontWeight.bold)),
          if (enabled) Text('Backup codes remaining: ${status?['backup_codes_remaining'] ?? 0}'),
          if (enabled || enrollment) ...[
            field('Current password', password, 'mfa-password', 128),
            if (!enabled && secret == null)
              FilledButton(key: const Key('start-mfa'), onPressed: busy ? null : () => run(() async {
                final result = await widget.api.startMfa(password.text);
                if (mounted) setState(() => secret = string(result, 'secret'));
              }), child: const Text('Set up authenticator')),
            if (secret != null) ...[
              const Text('Add this setup key to a trusted authenticator app (time-based, 6 digits). Keep it private. Setup expires in 10 minutes.'),
              SelectableText(secret!, key: const Key('mfa-secret')),
            ],
            if (enabled || secret != null) ...[
              field(enabled ? 'Authenticator or backup code' : 'Six-digit authenticator code', factor, 'mfa-factor', 64),
              FilledButton(key: const Key('confirm-mfa'), onPressed: busy ? null : () => run(() async {
                if (enabled) {
                  await widget.api.disableMfa(password.text, factor.text.trim());
                  if (context.mounted) Navigator.pop(context);
                } else {
                  final codes = await widget.api.confirmMfa(password.text, factor.text.trim());
                  if (mounted) setState(() { backup = codes; secret = null; password.clear(); factor.clear(); });
                }
              }), child: Text(enabled ? 'Disable authenticator' : 'Enable authenticator')),
            ],
          ] else const Text('Authenticator enrollment is not configured.', style: TextStyle(color: muted)),
        ] else if (!busy && widget.api.signedIn)
          TextButton(onPressed: load, child: const Text('Retry')),
        if (message != null) Text(message!, style: const TextStyle(color: mint)),
        if (error != null) Text(error!, style: const TextStyle(color: coral)),
      ]),
      actions: [TextButton(key: const Key('close-identity'), onPressed: busy ? null : () => Navigator.pop(context),
        child: Text(backup.isNotEmpty ? 'Done — sign in again' : 'Close'))],
    );
  }
}

class RecoveryDialog extends StatefulWidget {
  const RecoveryDialog({super.key, required this.api, required this.initialEmail});
  final DevGuardApi api;
  final String initialEmail;
  @override
  State<RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<RecoveryDialog> {
  late final TextEditingController email = TextEditingController(text: widget.initialEmail);
  final code = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool requested = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    email.dispose(); code.dispose(); password.dispose(); confirmation.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (!email.text.contains('@') || (requested &&
        (code.text.trim().length != 43 || !validNewPassword(password.text) || password.text != confirmation.text))) {
      setState(() => error = 'Check the email, recovery code and matching new password.');
      return;
    }
    setState(() { busy = true; error = null; });
    try {
      if (!requested) {
        await widget.api.requestPasswordRecovery(email.text);
        if (mounted) setState(() => requested = true);
      } else {
        await widget.api.finishPasswordRecovery(email.text, code.text.trim(), password.text);
        if (mounted) Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = e is ApiFailure ? e.message : 'Recovery could not continue. Please retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget secretField(String label, TextEditingController controller, Key key, int max) => Padding(
    padding: const EdgeInsets.only(top: 12), child: TextField(key: key, controller: controller,
      obscureText: true, enabled: !busy, autocorrect: false, enableSuggestions: false,
      inputFormatters: [LengthLimitingTextInputFormatter(max)], decoration: InputDecoration(labelText: label)));

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Recover your account'),
    scrollable: true,
    content: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(key: const Key('recovery-email'), controller: email, enabled: !busy && !requested,
        keyboardType: TextInputType.emailAddress, autocorrect: false,
        inputFormatters: [LengthLimitingTextInputFormatter(254)],
        decoration: const InputDecoration(labelText: 'Account email')),
      const SizedBox(height: 12),
      Text(requested ? 'If the account is eligible, a code will arrive by email. It expires in 15 minutes.' :
        'Request a one-time recovery code for your account.', style: const TextStyle(color: muted)),
      if (requested) ...[
        secretField('Recovery code', code, const Key('recovery-code'), 43),
        const Text(passwordHint, style: TextStyle(color: muted)),
        secretField('New password', password, const Key('recovery-password'), 128),
        secretField('Confirm new password', confirmation, const Key('recovery-confirmation'), 128),
      ],
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12),
        child: Text(error!, style: const TextStyle(color: coral))),
    ]),
    actions: [
      TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('submit-recovery'), onPressed: busy ? null : submit,
        child: Text(busy ? 'Please wait…' : requested ? 'Reset password' : 'Request code')),
    ],
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.api, required this.onLogin});
  final DevGuardApi api;
  final Future<void> Function(Json) onLogin;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  final factor = TextEditingController();
  bool requiresFactor = false;
  bool register = false;
  bool busy = false;
  bool obscure = true;
  String? error;
  String? notice;

  @override
  void dispose() {
    email.dispose(); password.dispose(); name.dispose(); factor.dispose();
    super.dispose();
  }

  Future<void> recover() async {
    final changed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (_) => RecoveryDialog(api: widget.api, initialEmail: email.text));
    if (mounted && changed == true) {
      password.clear(); factor.clear();
      setState(() { requiresFactor = false; error = null; notice = 'Password reset. Sign in with your new password.'; });
    }
  }

  Future<void> submit() async {
    if (busy) return;
    if (!email.text.contains('@') || password.text.isEmpty || (register && (name.text.trim().length < 2 || !validNewPassword(password.text)))) {
      setState(() => error = 'Enter a valid email and password.${register ? " Enter a name and follow the password rules." : ""}');
      return;
    }
    if (requiresFactor && factor.text.trim().isEmpty) {
      setState(() => error = 'Enter your authenticator or unused backup code.');
      return;
    }
    final wasRegistering = register;
    setState(() { busy = true; error = null; notice = null; });
    try {
      if (wasRegistering) await widget.api.register(name.text, email.text, password.text);
      final user = await widget.api.login(email.text, password.text, mfaCode: requiresFactor ? factor.text.trim() : null);
      if (!mounted) return;
      password.clear(); factor.clear();
      await widget.onLogin(user);
    } catch (e) {
      if (mounted) {
        setState(() {
          if (e is ApiFailure && e.status == 428) {
            requiresFactor = true;
          }
          error = e is ApiFailure ? e.message : 'Unable to sign in. Please retry.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 980),
        child: LayoutBuilder(builder: (context, c) {
          final form = Surface(color: panel, padding: 24, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Brand(), const SizedBox(height: 24),
            Text(register ? 'Create your account' : 'Welcome back', style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
            const SizedBox(height: 7), const Text('Connect to your DevGuard workspace.', style: TextStyle(color: muted)),
            const SizedBox(height: 23),
            if (register) ...[
              TextField(controller: name, enabled: !busy, maxLength: 80, decoration: const InputDecoration(labelText: 'Full name')),
              const SizedBox(height: 8),
            ],
            TextField(key: const Key('email'), controller: email, enabled: !busy, keyboardType: TextInputType.emailAddress,
              autocorrect: false, decoration: const InputDecoration(labelText: 'Email address', prefixIcon: Icon(Icons.email_outlined)),
              inputFormatters: [LengthLimitingTextInputFormatter(254)]),
            const SizedBox(height: 14),
            TextField(key: const Key('password'), controller: password, obscureText: obscure, enabled: !busy,
              inputFormatters: [LengthLimitingTextInputFormatter(128)], onSubmitted: (_) => submit(),
              decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(onPressed: () => setState(() => obscure = !obscure), tooltip: obscure ? 'Show password' : 'Hide password', icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
            if (requiresFactor) Padding(padding: const EdgeInsets.only(top: 14), child: TextField(
              key: const Key('login-mfa-code'), controller: factor, obscureText: true, enabled: !busy,
              autocorrect: false, enableSuggestions: false, inputFormatters: [LengthLimitingTextInputFormatter(64)],
              decoration: const InputDecoration(labelText: 'Authenticator or backup code'))),
            if (register) const Padding(padding: EdgeInsets.only(top: 8), child: Text(passwordHint, style: TextStyle(color: muted))),
            if (!register) Align(alignment: Alignment.centerRight, child: TextButton(
              key: const Key('forgot-password'), onPressed: busy ? null : recover, child: const Text('Forgot password?'))),
            if (notice != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(notice!, style: const TextStyle(color: mint))),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(error!, style: const TextStyle(color: coral))),
            const SizedBox(height: 20),
            FilledButton(onPressed: busy ? null : submit, child: busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(register ? 'Create account' : 'Sign in')),
            const SizedBox(height: 9),
            TextButton(onPressed: busy ? null : () => setState(() { register = !register; requiresFactor = false; error = null; password.clear(); factor.clear(); }),
              child: Text(register ? 'Already have an account? Sign in' : 'New to DevGuard? Create an account')),
            const SizedBox(height: 12),
            const Row(children: [
              Icon(Icons.lock_outline, color: mint, size: 17), SizedBox(width: 8),
              Expanded(child: Text('HTTPS connection • session held in memory', style: TextStyle(color: muted, fontSize: 12))),
            ]),
          ]));
          if (c.maxWidth < 780) return Center(child: SizedBox(width: 460, child: form));
          return Row(children: [
            const Expanded(child: Padding(padding: EdgeInsets.only(right: 42), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DevGuardMark(90), SizedBox(height: 20),
              Text('Build with confidence.', style: TextStyle(fontSize: 48, height: 1.05, fontWeight: FontWeight.w800)),
              SizedBox(height: 16),
              Text('A security and quality workspace for software engineers. Inspect code, assess authorized web targets, and review evidence before you ship.', style: TextStyle(color: muted, height: 1.55, fontSize: 17)),
              SizedBox(height: 28),
              Text('Source analysis  •  Web checks  •  Threat screening', style: TextStyle(color: mint, fontWeight: FontWeight.w600)),
            ]))),
            SizedBox(width: 445, child: form),
          ]);
        }),
      ),
    ))),
  );
}
