// ديوان العشيرة — Flutter + Supabase
// © عمر كريم
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const supaUrl = String.fromEnvironment('SUPABASE_URL');
const supaKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const buildNo = int.fromEnvironment('BUILD_NUMBER', defaultValue: 1);
const ghRepo = 'hawk20152015-lab/ashira';
const mailDomain = 'ashira.app'; // اسم المستخدم يتحول داخلياً إلى user@ashira.app

SupabaseClient get sb => Supabase.instance.client;

// ===================== البيانات =====================
typedef Rec = Map<String, dynamic>;

num n(dynamic v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;

class Data {
  static List<Rec> houses = [], members = [], fund = [], events = [], loans = [], repayments = [], profiles = [];
  static String clan = 'ديوان العشيرة';
  static int elig = 18;
  static Rec? me;
  static bool get isAdmin => me?['role'] == 'admin';

  static Future<List<Rec>> _t(String t, [String order = 'id']) async =>
      List<Rec>.from(await sb.from(t).select().order(order));

  static Future<void> loadMe() async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null) {
      me = null;
      return;
    }
    final r = await sb.from('profiles').select().eq('user_id', uid);
    me = r.isEmpty ? null : r.first;
  }

  static Future<void> loadAll() async {
    final s = await _t('settings', 'k');
    for (final r in s) {
      if (r['k'] == 'clan_name') clan = r['v'] ?? clan;
      if (r['k'] == 'elig_age') elig = int.tryParse('${r['v']}') ?? 18;
    }
    houses = await _t('houses', 'name');
    members = await _t('members', 'name');
    fund = await _t('fund', 'date');
    fund = fund.reversed.toList();
    events = await _t('events', 'date');
    events = events.reversed.toList();
    loans = await _t('loans', 'date');
    loans = loans.reversed.toList();
    repayments = await _t('repayments');
    profiles = isAdmin ? await _t('profiles', 'username') : [];
  }

  static Rec? member(dynamic id) => members.where((m) => m['id'] == id).firstOrNull;
  static Rec? house(dynamic id) => houses.where((h) => h['id'] == id).firstOrNull;
  static List<Rec> membersOf(dynamic hid) => members.where((m) => m['house_id'] == hid).toList()
    ..sort((a, b) => n(a['birth_year']).compareTo(n(b['birth_year'])));
  static num paid(dynamic loanId) =>
      repayments.where((r) => r['loan_id'] == loanId).fold<num>(0, (a, r) => a + n(r['amount']));
  static bool eligible(Rec m) => (ageOf(m['birth_year']) ?? -1) >= elig;
  static Map<String, String> memberOptions({bool none = false}) => {
        if (none) '': '— بدون —',
        for (final m in members)
          '${m['id']}': '${m['name']}${house(m['house_id']) != null ? ' (بيت ${house(m['house_id'])!['name']})' : ''}'
      };
}

// ===================== أدوات =====================
String today() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

int? ageOf(dynamic by) => by == null ? null : DateTime.now().year - n(by).toInt();

String money(num v) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '${neg ? '-' : ''}$b د.ع';
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

/// ينفّذ عملية على السيرفر ويعرض الخطأ بالعربي إن وجد
Future<bool> run(BuildContext c, Future<void> Function() f) async {
  try {
    await f();
    return true;
  } on AuthException catch (e) {
    if (c.mounted) toast(c, 'خطأ بالحساب: ${e.message}');
  } on PostgrestException catch (e) {
    if (c.mounted) toast(c, 'خطأ بالسيرفر: ${e.message}');
  } catch (e) {
    if (c.mounted) toast(c, 'خطأ: $e');
  }
  return false;
}

Future<bool> confirm(BuildContext c, String msg) async =>
    await showDialog<bool>(
      context: c,
      builder: (_) => AlertDialog(content: Text(msg), actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف', style: TextStyle(color: Colors.red))),
      ]),
    ) ??
    false;

class FieldDef {
  final String key, label;
  final String? def;
  final bool number, multi, required, secret;
  final Map<String, String>? options;
  FieldDef(this.key, this.label,
      {this.def, this.number = false, this.multi = false, this.required = false, this.secret = false, this.options});
}

Future<Map<String, String>?> formDialog(BuildContext c, String title, List<FieldDef> fields,
    {Map<String, String>? initial}) {
  final ctrls = {for (final f in fields) f.key: TextEditingController(text: initial?[f.key] ?? f.def)};
  final drop = <String, String?>{
    for (final f in fields.where((f) => f.options != null))
      f.key: initial?[f.key] ?? f.def ?? f.options!.keys.firstOrNull
  };
  return showDialog<Map<String, String>>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: fields.map((f) {
              if (f.options != null) {
                return DropdownButtonFormField<String>(
                  value: f.options!.containsKey(drop[f.key]) ? drop[f.key] : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: f.label),
                  items: f.options!.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setS(() => drop[f.key] = v),
                );
              }
              return TextField(
                controller: ctrls[f.key],
                obscureText: f.secret,
                keyboardType: f.number ? TextInputType.number : TextInputType.text,
                maxLines: f.multi ? 3 : 1,
                decoration: InputDecoration(labelText: f.label),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              final out = <String, String>{};
              for (final f in fields) {
                out[f.key] = f.options != null ? (drop[f.key] ?? '') : ctrls[f.key]!.text.trim();
                if (f.required && out[f.key]!.isEmpty) {
                  toast(ctx, 'املأ حقل: ${f.label}');
                  return;
                }
              }
              Navigator.pop(ctx, out);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    ),
  );
}

Map<String, String> asStrings(Rec r) => r.map((k, v) => MapEntry(k, '${v ?? ''}'));

/// صفحة أساسية: سحب للتحديث + زر إضافة للأدمن فقط
abstract class LiveState<T extends StatefulWidget> extends State<T> {
  Future<void> refresh() async {
    await run(context, Data.loadAll);
    if (mounted) setState(() {});
  }
}

// ===================== التشغيل =====================
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supaUrl.isNotEmpty) await Supabase.initialize(url: supaUrl, anonKey: supaKey);
  runApp(const AshiraApp());
}

class AshiraApp extends StatelessWidget {
  const AshiraApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'ديوان العشيرة',
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(colorSchemeSeed: const Color(0xFF7A5C2E), useMaterial3: true),
        home: supaUrl.isEmpty
            ? const Scaffold(body: Center(child: Text('التطبيق غير مربوط بالسيرفر (SUPABASE_URL)')))
            : const Gate(),
      );
}

/// يقرر: تسجيل دخول أو الرئيسية
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  bool loading = true;

  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    setState(() => loading = true);
    if (sb.auth.currentUser != null) {
      final ok = await run(context, () async {
        await Data.loadMe();
        if (Data.me != null) await Data.loadAll();
      });
      if (ok && Data.me == null) {
        await sb.auth.signOut();
        if (mounted) toast(context, 'هذا الحساب غير مفعّل، راجع الأدمن');
      }
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (sb.auth.currentUser == null || Data.me == null) return LoginPage(onDone: start);
    return Home(onLogout: () async {
      await sb.auth.signOut();
      Data.me = null;
      start();
    });
  }
}

// ===================== تسجيل الدخول =====================
class LoginPage extends StatefulWidget {
  final VoidCallback onDone;
  const LoginPage({super.key, required this.onDone});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final user = TextEditingController(), pass = TextEditingController();
  bool busy = false;

  String email() => '${user.text.trim().toLowerCase()}@$mailDomain';

  Future<void> login() async {
    if (user.text.trim().isEmpty || pass.text.isEmpty) return toast(context, 'اكتب اسم المستخدم وكلمة المرور');
    setState(() => busy = true);
    final ok = await run(context, () => sb.auth.signInWithPassword(email: email(), password: pass.text));
    if (mounted) setState(() => busy = false);
    if (ok) widget.onDone();
  }

  Future<void> setupAdmin() async {
    if (user.text.trim().isEmpty || pass.text.length < 6) {
      return toast(context, 'اكتب اسم مستخدم وكلمة مرور (6 أحرف أو أكثر) للأدمن');
    }
    setState(() => busy = true);
    bool claimed = false;
    final ok = await run(context, () async {
      final r = await sb.auth.signUp(email: email(), password: pass.text);
      if (r.session == null) {
        throw const AuthException('عطّل خيار Confirm email من إعدادات Supabase');
      }
      claimed = await sb.rpc('claim_admin') == true;
    });
    if (mounted) setState(() => busy = false);
    if (!ok) return;
    if (!claimed) {
      await sb.auth.signOut();
      if (mounted) toast(context, 'يوجد أدمن مسبقاً، لا يمكن إنشاء أدمن ثاني من هنا');
      return;
    }
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(24), children: [
            const SizedBox(height: 40),
            Icon(Icons.groups, size: 80, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            const Text('ديوان العشيرة', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 32),
            TextField(controller: user, decoration: const InputDecoration(labelText: 'اسم المستخدم', prefixIcon: Icon(Icons.person))),
            const SizedBox(height: 12),
            TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور', prefixIcon: Icon(Icons.lock))),
            const SizedBox(height: 24),
            FilledButton(onPressed: busy ? null : login, child: busy ? const CircularProgressIndicator() : const Text('دخول')),
            const SizedBox(height: 32),
            TextButton(onPressed: busy ? null : setupAdmin, child: const Text('أول مرة؟ إنشاء حساب الأدمن')),
            const SizedBox(height: 24),
            const Text('© عمر كريم — نسخة $buildNo', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
          ]),
        ),
      );
}

// ===================== الرئيسية =====================
class Home extends StatefulWidget {
  final VoidCallback onLogout;
  const Home({super.key, required this.onLogout});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends LiveState<Home> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => checkUpdate());
  }

  Future<void> checkUpdate() async {
    try {
      // آخر إصدار منشور على GitHub Releases
      final res = await http.get(Uri.parse('https://api.github.com/repos/$ghRepo/releases/latest'));
      if (res.statusCode != 200) return;
      final r = jsonDecode(res.body) as Map<String, dynamic>;
      final latest = int.tryParse('${r['tag_name']}'.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      final assets = (r['assets'] as List?) ?? [];
      final apk = assets.cast<Map>().where((a) => '${a['name']}'.endsWith('.apk')).firstOrNull;
      if (latest > buildNo && apk != null && mounted) {
        showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('تحديث جديد متوفر'),
            content: Text('النسخة $latest\n${r['body'] ?? ''}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('لاحقاً')),
              FilledButton(
                onPressed: () => launchUrl(Uri.parse('${apk['browser_download_url']}'), mode: LaunchMode.externalApplication),
                child: const Text('تنزيل التحديث'),
              ),
            ],
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> open(Widget w) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final eligCount = Data.members.where(Data.eligible).length;
    final fundNet = Data.fund.fold<num>(0, (a, r) => a + (r['kind'] == 'مصروف' ? -n(r['amount']) : n(r['amount'])));
    final loansOut = Data.loans.fold<num>(0, (a, l) => a + n(l['amount']) - Data.paid(l['id']));
    final myHouse = Data.house(Data.me?['house_id']);
    final tiles = [
      ('البيوت والأفراد', Icons.house, const HousesPage()),
      ('المستحقون', Icons.verified_user, const EligiblePage()),
      ('الصندوق', Icons.account_balance_wallet, const FundPage()),
      ('القروض', Icons.handshake, const LoansPage()),
      ('المناسبات', Icons.campaign, const EventsPage()),
      ('شجرة النسب', Icons.account_tree, const TreePage()),
      if (Data.isAdmin) ('حسابات البيوت', Icons.manage_accounts, const AccountsPage()),
      if (Data.isAdmin) ('الإعدادات', Icons.settings, const SettingsPage()),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(Data.clan),
        actions: [
          IconButton(icon: const Icon(Icons.system_update), tooltip: 'فحص التحديثات', onPressed: () async {
            await checkUpdate();
            if (mounted) toast(context, 'نسختك الحالية: $buildNo');
          }),
          IconButton(icon: const Icon(Icons.logout), tooltip: 'خروج', onPressed: widget.onLogout),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Text(
            'أهلاً ${Data.me?['username']} — ${Data.isAdmin ? 'أدمن' : 'حساب بيت ${myHouse?['name'] ?? ''} (مشاهدة فقط)'}',
            style: const TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(spacing: 24, runSpacing: 12, children: [
                _stat('البيوت', '${Data.houses.length}'),
                _stat('الأفراد', '${Data.members.length}'),
                _stat('المستحقون (${Data.elig}+)', '$eligCount'),
                _stat('رصيد الصندوق', money(fundNet - loansOut)),
                _stat('قروض غير مسددة', money(loansOut)),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.4,
            children: tiles
                .map((t) => Card(
                      child: InkWell(
                        onTap: () => open(t.$3),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(t.$2, size: 40, color: Theme.of(context).colorScheme.primary),
                          const SizedBox(height: 8),
                          Text(t.$1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ]),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 16),
          const Center(child: Text('© عمر كريم — نسخة $buildNo', style: TextStyle(color: Colors.grey))),
        ]),
      ),
    );
  }

  Widget _stat(String l, String v) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l, style: const TextStyle(color: Colors.grey)),
        Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      ]);
}

Widget? addButton(VoidCallback f, {String? label, IconData icon = Icons.add}) => !Data.isAdmin
    ? null
    : label == null
        ? FloatingActionButton(onPressed: f, child: Icon(icon))
        : FloatingActionButton.extended(onPressed: f, icon: Icon(icon), label: Text(label));

// ===================== البيوت =====================
class HousesPage extends StatefulWidget {
  const HousesPage({super.key});
  @override
  State<HousesPage> createState() => _HousesPageState();
}

class _HousesPageState extends LiveState<HousesPage> {
  String search = '';

  Future<void> edit([Rec? r]) async {
    final v = await formDialog(context, r == null ? 'إضافة بيت' : 'تعديل بيت', [
      FieldDef('name', 'اسم البيت', required: true),
      FieldDef('head', 'رب البيت'),
      FieldDef('phone', 'رقم الهاتف', number: true),
      FieldDef('notes', 'ملاحظات', multi: true),
    ], initial: r == null ? null : asStrings(r));
    if (v == null || !mounted) return;
    if (await run(context, () async {
      r == null ? await sb.from('houses').insert(v) : await sb.from('houses').update(v).eq('id', r['id']);
    })) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final list = Data.houses.where((r) => '${r['name']} ${r['head'] ?? ''}'.contains(search)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('البيوت')),
      floatingActionButton: addButton(() => edit(), label: 'بيت جديد'),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث عن بيت'),
              onChanged: (s) => setState(() => search = s),
            ),
          ),
          if (list.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('لا توجد بيوت'))),
          ...list.map((r) => ListTile(
                leading: CircleAvatar(child: Text('${Data.membersOf(r['id']).length}')),
                title: Text('بيت ${r['name']}'),
                subtitle: Text('رب البيت: ${r['head'] ?? '-'}'),
                trailing: !Data.isAdmin
                    ? null
                    : PopupMenuButton(
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'e', child: Text('تعديل')),
                          PopupMenuItem(value: 'd', child: Text('حذف')),
                        ],
                        onSelected: (s) async {
                          if (s == 'e') edit(r);
                          if (s == 'd' && await confirm(context, 'حذف البيت وكل أفراده؟') && mounted) {
                            if (await run(context, () => sb.from('houses').delete().eq('id', r['id']))) refresh();
                          }
                        },
                      ),
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => HouseDetail(house: r)));
                  if (mounted) setState(() {});
                },
              )),
        ]),
      ),
    );
  }
}

class HouseDetail extends StatefulWidget {
  final Rec house;
  const HouseDetail({super.key, required this.house});
  @override
  State<HouseDetail> createState() => _HouseDetailState();
}

class _HouseDetailState extends LiveState<HouseDetail> {
  Future<void> edit([Rec? r]) async {
    final fathers = Data.memberOptions(none: true);
    if (r != null) fathers.remove('${r['id']}');
    final init = r == null ? null : asStrings(r);
    if (init != null && r!['birth_year'] != null) init['age'] = '${ageOf(r['birth_year'])}';
    final v = await formDialog(
        context,
        r == null ? 'إضافة فرد' : 'تعديل فرد',
        [
          FieldDef('name', 'الاسم', required: true),
          FieldDef('age', 'العمر (بالسنوات)', number: true),
          FieldDef('gender', 'الجنس', def: 'ذكر', options: {'ذكر': 'ذكر', 'أنثى': 'أنثى'}),
          FieldDef('father_id', 'الأب (لشجرة النسب)', def: '', options: fathers),
          FieldDef('phone', 'الهاتف', number: true),
        ],
        initial: init);
    if (v == null || !mounted) return;
    final age = int.tryParse(v['age'] ?? '');
    final data = {
      'house_id': widget.house['id'],
      'name': v['name'],
      'birth_year': age == null ? null : DateTime.now().year - age,
      'gender': v['gender'],
      'father_id': int.tryParse(v['father_id'] ?? ''),
      'phone': v['phone'],
    };
    if (await run(context, () async {
      r == null ? await sb.from('members').insert(data) : await sb.from('members').update(data).eq('id', r['id']);
    })) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final rows = Data.membersOf(widget.house['id']);
    final eligCount = rows.where(Data.eligible).length;
    return Scaffold(
      appBar: AppBar(title: Text('بيت ${widget.house['name']}')),
      floatingActionButton: addButton(() => edit(), label: 'فرد جديد', icon: Icons.person_add),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('عدد الأفراد: ${rows.length}   •   المستحقون (${Data.elig} سنة فأكثر): $eligCount',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          ...rows.map((r) {
            final a = ageOf(r['birth_year']);
            final ok = Data.eligible(r);
            final father = Data.member(r['father_id']);
            return ListTile(
              leading: Icon(r['gender'] == 'أنثى' ? Icons.woman : Icons.man),
              title: Text('${r['name']}'),
              subtitle: Text('العمر: ${a ?? 'غير محدد'}${father != null ? '  •  ابن/بنت ${father['name']}' : ''}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Chip(
                  label: Text(ok ? 'مستحق' : 'غير مستحق'),
                  backgroundColor: ok ? Colors.green.shade100 : Colors.grey.shade200,
                ),
                if (Data.isAdmin)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await confirm(context, 'حذف ${r['name']}؟') && mounted) {
                        if (await run(context, () => sb.from('members').delete().eq('id', r['id']))) refresh();
                      }
                    },
                  ),
              ]),
              onTap: Data.isAdmin ? () => edit(r) : null,
            );
          }),
        ]),
      ),
    );
  }
}

// ===================== المستحقون =====================
class EligiblePage extends StatefulWidget {
  const EligiblePage({super.key});
  @override
  State<EligiblePage> createState() => _EligiblePageState();
}

class _EligiblePageState extends LiveState<EligiblePage> {
  @override
  Widget build(BuildContext context) {
    final rows = Data.members.where(Data.eligible).toList();
    return Scaffold(
      appBar: AppBar(title: Text('المستحقون (${Data.elig} سنة فأكثر)')),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(children: [
          Padding(padding: const EdgeInsets.all(12), child: Text('العدد: ${rows.length}')),
          ...rows.map((r) => ListTile(
                title: Text('${r['name']}'),
                subtitle: Text('بيت ${Data.house(r['house_id'])?['name'] ?? '-'}'),
                trailing: Text('${ageOf(r['birth_year'])} سنة'),
              )),
        ]),
      ),
    );
  }
}

// ===================== الصندوق =====================
class FundPage extends StatefulWidget {
  const FundPage({super.key});
  @override
  State<FundPage> createState() => _FundPageState();
}

class _FundPageState extends LiveState<FundPage> {
  Future<void> add() async {
    final v = await formDialog(context, 'حركة صندوق', [
      FieldDef('kind', 'النوع', def: 'اشتراك', options: {
        'اشتراك': 'اشتراك', 'تبرع': 'تبرع', 'فصل/دية': 'فصل / دية', 'مصروف': 'مصروف (صرف من الصندوق)'
      }),
      FieldDef('member_id', 'الشخص', def: '', options: Data.memberOptions(none: true)),
      FieldDef('amount', 'المبلغ', number: true, required: true),
      FieldDef('date', 'التاريخ', def: today()),
      FieldDef('note', 'ملاحظة'),
    ]);
    if (v == null || !mounted) return;
    if (await run(
        context,
        () => sb.from('fund').insert({
              'kind': v['kind'],
              'member_id': int.tryParse(v['member_id'] ?? ''),
              'amount': num.tryParse(v['amount']!) ?? 0,
              'date': v['date'],
              'note': v['note'],
            }))) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final rows = Data.fund;
    final inSum = rows.where((r) => r['kind'] != 'مصروف').fold<num>(0, (a, r) => a + n(r['amount']));
    final outSum = rows.where((r) => r['kind'] == 'مصروف').fold<num>(0, (a, r) => a + n(r['amount']));
    return Scaffold(
      appBar: AppBar(title: const Text('الصندوق')),
      floatingActionButton: addButton(add),
      body: RefreshIndicator(
        onRefresh: refresh,
        child: ListView(children: [
          Card(
            margin: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                Text('الوارد\n${money(inSum)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.green)),
                Text('المصروف\n${money(outSum)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                Text('الصافي\n${money(inSum - outSum)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
            ),
          ),
          ...rows.map((r) => ListTile(
                leading: Icon(r['kind'] == 'مصروف' ? Icons.arrow_upward : Icons.arrow_downward,
                    color: r['kind'] == 'مصروف' ? Colors.red : Colors.green),
                title: Text('${r['kind']} — ${money(n(r['amount']))}'),
                subtitle: Text('${Data.member(r['member_id'])?['name'] ?? ''}  ${r['date']}  ${r['note'] ?? ''}'),
                onLongPress: !Data.isAdmin
                    ? null
                    : () async {
                        if (await confirm(context, 'حذف هذه الحركة؟') && mounted) {
                          if (await run(context, () => sb.from('fund').delete().eq('id', r['id']))) refresh();
                        }
                      },
              )),
        ]),
      ),
    );
  }
}

// ===================== القروض =====================
class LoansPage extends StatefulWidget {
  const LoansPage({super.key});
  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends LiveState<LoansPage> {
  Future<void> add() async {
    if (Data.members.isEmpty) return toast(context, 'أضف أفراداً أولاً');
    final v = await formDialog(context, 'قرض جديد', [
      FieldDef('member_id', 'المقترض', options: Data.memberOptions()),
      FieldDef('amount', 'مبلغ القرض', number: true, required: true),
      FieldDef('date', 'التاريخ', def: today()),
      FieldDef('note', 'ملاحظة / موعد السداد'),
    ]);
    if (v == null || !mounted) return;
    if (await run(
        context,
        () => sb.from('loans').insert({
              'member_id': int.tryParse(v['member_id'] ?? ''),
              'amount': num.tryParse(v['amount']!) ?? 0,
              'date': v['date'],
              'note': v['note'],
            }))) refresh();
  }

  Future<void> repay(Rec r, num rest) async {
    final v = await formDialog(context, 'تسديد — ${Data.member(r['member_id'])?['name'] ?? ''}', [
      FieldDef('amount', 'المبلغ المسدد (المتبقي ${money(rest)})', number: true, required: true, def: '${rest.round()}'),
      FieldDef('date', 'التاريخ', def: today()),
    ]);
    if (v == null || !mounted) return;
    if (await run(
        context,
        () => sb.from('repayments').insert(
            {'loan_id': r['id'], 'amount': num.tryParse(v['amount']!) ?? 0, 'date': v['date']}))) refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('القروض')),
        floatingActionButton: addButton(add),
        body: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(children: [
            if (Data.loans.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('لا توجد قروض'))),
            ...Data.loans.map((r) {
              final paid = Data.paid(r['id']);
              final rest = n(r['amount']) - paid;
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ListTile(
                  title: Text('${Data.member(r['member_id'])?['name'] ?? '-'} — ${money(n(r['amount']))}'),
                  subtitle: Text('${r['date']}  •  المسدد ${money(paid)}  •  المتبقي ${money(rest)}\n${r['note'] ?? ''}'),
                  isThreeLine: true,
                  trailing: rest <= 0
                      ? const Chip(label: Text('مسدد'), backgroundColor: Color(0xFFC8E6C9))
                      : Data.isAdmin
                          ? FilledButton(onPressed: () => repay(r, rest), child: const Text('تسديد'))
                          : null,
                  onLongPress: !Data.isAdmin
                      ? null
                      : () async {
                          if (await confirm(context, 'حذف القرض وتسديداته؟') && mounted) {
                            if (await run(context, () => sb.from('loans').delete().eq('id', r['id']))) refresh();
                          }
                        },
                ),
              );
            }),
          ]),
        ),
      );
}

// ===================== المناسبات =====================
class EventsPage extends StatefulWidget {
  const EventsPage({super.key});
  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends LiveState<EventsPage> {
  static const kinds = {'وفاة': 'وفاة / فاتحة', 'فرح': 'فرح / زواج', 'اجتماع': 'اجتماع', 'إعلان': 'إعلان'};

  Future<void> edit([Rec? r]) async {
    final v = await formDialog(
        context,
        r == null ? 'مناسبة جديدة' : 'تعديل',
        [
          FieldDef('kind', 'النوع', def: 'إعلان', options: kinds),
          FieldDef('title', 'العنوان', required: true),
          FieldDef('date', 'التاريخ', def: today()),
          FieldDef('details', 'التفاصيل (المكان، الوقت...)', multi: true),
        ],
        initial: r == null ? null : asStrings(r));
    if (v == null || !mounted) return;
    if (await run(context, () async {
      r == null ? await sb.from('events').insert(v) : await sb.from('events').update(v).eq('id', r['id']);
    })) refresh();
  }

  IconData icon(String? k) => switch (k) {
        'وفاة' => Icons.local_florist,
        'فرح' => Icons.celebration,
        'اجتماع' => Icons.groups,
        _ => Icons.campaign,
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المناسبات والإعلانات')),
        floatingActionButton: addButton(() => edit()),
        body: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            children: Data.events
                .map((r) => Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: Icon(icon(r['kind'])),
                        title: Text('${r['title']}'),
                        subtitle: Text('${r['kind']} • ${r['date']}\n${r['details'] ?? ''}'),
                        onTap: Data.isAdmin ? () => edit(r) : null,
                        onLongPress: !Data.isAdmin
                            ? null
                            : () async {
                                if (await confirm(context, 'حذف المناسبة؟') && mounted) {
                                  if (await run(context, () => sb.from('events').delete().eq('id', r['id']))) refresh();
                                }
                              },
                      ),
                    ))
                .toList(),
          ),
        ),
      );
}

// ===================== شجرة النسب =====================
class TreePage extends StatelessWidget {
  const TreePage({super.key});

  Widget node(Rec m, int depth) {
    final kids = Data.members.where((x) => x['father_id'] == m['id']).toList()
      ..sort((a, b) => n(a['birth_year']).compareTo(n(b['birth_year'])));
    final a = ageOf(m['birth_year']);
    final label = '${m['name']}${a != null ? '  ($a سنة)' : ''}';
    if (kids.isEmpty) {
      return ListTile(
        contentPadding: EdgeInsetsDirectional.only(start: 16.0 + depth * 20),
        leading: const Icon(Icons.person_outline),
        title: Text(label),
      );
    }
    return ExpansionTile(
      tilePadding: EdgeInsetsDirectional.only(start: 16.0 + depth * 20, end: 16),
      leading: const Icon(Icons.person),
      title: Text(label),
      subtitle: Text('${kids.length} من الأبناء'),
      children: kids.map((k) => node(k, depth + 1)).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ids = Data.members.map((m) => m['id']).toSet();
    final roots = Data.members.where((m) => m['father_id'] == null || !ids.contains(m['father_id'])).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('شجرة النسب')),
      body: Data.members.isEmpty
          ? const Center(child: Text('حدد "الأب" لكل فرد لتتكون الشجرة'))
          : ListView(children: roots.map((r) => node(r, 0)).toList()),
    );
  }
}

// ===================== حسابات البيوت (أدمن) =====================
class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});
  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends LiveState<AccountsPage> {
  Future<void> add() async {
    if (Data.houses.isEmpty) return toast(context, 'أضف بيتاً أولاً');
    final v = await formDialog(context, 'حساب جديد', [
      FieldDef('username', 'اسم المستخدم (إنكليزي بدون فراغات)', required: true),
      FieldDef('password', 'كلمة المرور (6 أحرف أو أكثر)', required: true),
      FieldDef('house_id', 'البيت', options: {for (final h in Data.houses) '${h['id']}': 'بيت ${h['name']}'}),
      FieldDef('role', 'الصلاحية', def: 'house', options: {'house': 'حساب بيت (مشاهدة فقط)', 'admin': 'أدمن'}),
    ]);
    if (v == null || !mounted) return;
    final u = v['username']!.toLowerCase();
    if (!RegExp(r'^[a-z0-9_.]+$').hasMatch(u)) return toast(context, 'اسم المستخدم بالحروف الإنكليزية والأرقام فقط');
    if (v['password']!.length < 6) return toast(context, 'كلمة المرور قصيرة');
    if (await run(context, () async {
      // عميل مؤقت حتى ما يطلع الأدمن من حسابه
      final tmp = SupabaseClient(supaUrl, supaKey, authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit));
      final r = await tmp.auth.signUp(email: '$u@$mailDomain', password: v['password']!);
      await tmp.dispose();
      if (r.user == null) throw const AuthException('تعذر إنشاء الحساب');
      await sb.from('profiles').insert({
        'user_id': r.user!.id,
        'username': u,
        'role': v['role'],
        'house_id': int.tryParse(v['house_id'] ?? ''),
      });
    })) {
      refresh();
      if (mounted) {
        showDialog(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('تم إنشاء الحساب'),
            content: SelectableText('اسم المستخدم: $u\nكلمة المرور: ${v['password']}\n\nأرسلها لصاحب البيت مع رابط التطبيق.'),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('حسابات البيوت')),
        floatingActionButton: addButton(add, label: 'حساب جديد', icon: Icons.person_add_alt),
        body: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('حذف الحساب يوقف دخوله فوراً. لتغيير كلمة المرور: احذف الحساب وسوّ واحد جديد باسم مستخدم آخر.',
                  style: TextStyle(color: Colors.grey)),
            ),
            ...Data.profiles.map((p) => ListTile(
                  leading: Icon(p['role'] == 'admin' ? Icons.admin_panel_settings : Icons.house),
                  title: Text('${p['username']}'),
                  subtitle: Text(p['role'] == 'admin' ? 'أدمن' : 'بيت ${Data.house(p['house_id'])?['name'] ?? '-'}'),
                  trailing: p['user_id'] == sb.auth.currentUser?.id
                      ? const Text('أنت')
                      : IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (await confirm(context, 'إيقاف حساب ${p['username']}؟') && mounted) {
                              if (await run(context, () => sb.from('profiles').delete().eq('user_id', p['user_id']))) refresh();
                            }
                          },
                        ),
                )),
          ]),
        ),
      );
}

// ===================== الإعدادات (أدمن) =====================
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final clan = TextEditingController(text: Data.clan);
  final age = TextEditingController(text: '${Data.elig}');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(controller: clan, decoration: const InputDecoration(labelText: 'اسم العشيرة / الديوان')),
          const SizedBox(height: 16),
          TextField(
            controller: age,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'سن الاستحقاق (بالسنوات)',
                helperText: 'كل فرد عمره يساوي أو أكبر من هذا الرقم يُحسب مستحقاً'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () async {
              final a = int.tryParse(age.text.trim());
              if (a == null || a < 0) return toast(context, 'اكتب سن صحيح');
              final name = clan.text.trim().isEmpty ? 'ديوان العشيرة' : clan.text.trim();
              final ok = await run(context, () async {
                await sb.from('settings').upsert([
                  {'k': 'clan_name', 'v': name},
                  {'k': 'elig_age', 'v': '$a'},
                ]);
                await Data.loadAll();
              });
              if (ok && context.mounted) Navigator.pop(context);
            },
            child: const Text('حفظ (يتطبق على كل البيوت)'),
          ),
        ]),
      );
}
