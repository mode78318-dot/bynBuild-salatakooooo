import 'package:adhan/adhan.dart' as ad;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'weather.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const dedication =
    'إهداء هذا البرنامج من محمد صبح إلى حبيبتي نورهان بمناسبة خطوبتنا، جعله الله في ميزان حسناتنا جميعًا';

// ---------------- الإشعارات ----------------
final _np = FlutterLocalNotificationsPlugin();

AndroidFlutterLocalNotificationsPlugin? get _android =>
    _np.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

@pragma('vm:entry-point')
void notifBackground(NotificationResponse r) {}

Future<void> initNotif() async {
  tzdata.initializeTimeZones();
  try {
    tz.setLocalLocation(
        tz.getLocation(await FlutterTimezone.getLocalTimezone()));
  } catch (_) {}
  await _np.initialize(const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveBackgroundNotificationResponse: notifBackground);
  await _android?.requestNotificationsPermission();
  if (!(await _android?.canScheduleExactNotifications() ?? true)) {
    await _android?.requestExactAlarmsPermission();
  }
}

String lastErr = '';

// الأذان يُجدوَل ويُشغَّل من كود أندرويد الأصلي (خدمة تشغيل صوت خاصة)
const _adhanCh = MethodChannel('tasbeeh/adhan');

Future<bool> schedule(int id, String title, String body, TimeOfDay t,
    {String? sound}) async {
  final now = tz.TZDateTime.now(tz.local);
  var d = tz.TZDateTime(tz.local, now.year, now.month, now.day, t.hour, t.minute);
  if (d.isBefore(now)) d = d.add(const Duration(days: 1));
  final adhan = sound != null;
  if (adhan) {
    try {
      await _np.cancel(id); // إلغاء أي جدولة قديمة بالإشعارات
    } catch (_) {}
    try {
      await _adhanCh.invokeMethod('schedule', {
        'id': id,
        'hour': t.hour,
        'minute': t.minute,
        'sound': sound,
        'title': title,
        'body': body,
      });
      return true;
    } catch (e) {
      lastErr = e.toString();
      return false;
    }
  }
  final snd = sound ?? 'notif_chime';
  final details = NotificationDetails(
    android: AndroidNotificationDetails(
      'ch_$snd',
      adhan ? 'الأذان' : 'التذكيرات',
      channelDescription: adhan ? 'أذان الصلوات' : 'تذكيرات الأذكار',
      importance: adhan ? Importance.max : Importance.high,
      priority: adhan ? Priority.max : Priority.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound(snd),
      audioAttributesUsage:
          adhan ? AudioAttributesUsage.alarm : AudioAttributesUsage.notification,
      category: adhan ? AndroidNotificationCategory.alarm : null,
      ongoing: adhan,
      autoCancel: !adhan,
      timeoutAfter: adhan ? 330000 : null,
      // زر ✕ لإيقاف الأذان يدويًا؛ بدونه يكمل الأذان للنهاية
      actions: adhan
          ? const [
              AndroidNotificationAction('stop_adhan', '✕ إيقاف الأذان',
                  cancelNotification: true),
            ]
          : null,
    ),
  );
  Future<void> go(AndroidScheduleMode m) => _np.zonedSchedule(
        id,
        title,
        body,
        d,
        details,
        androidScheduleMode: m,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
      );
  try {
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
    return true;
  } catch (e) {
    lastErr = e.toString();
    return false;
  }
}

Future<String> adhanSound(int id) async {
  final p = await SharedPreferences.getInstance();
  final base = id == 1 ? 'adhan_fajr' : 'adhan_normal';
  return (p.getBool('dua_on') ?? true) ? '${base}_dua' : base;
}

// ---------- حساب مواقيت الصلاة تلقائيًا من الموقع (بدون إنترنت) ----------
const prayerMethods = {
  'egyptian': 'الهيئة المصرية العامة للمساحة',
  'umm_al_qura': 'أم القرى (السعودية)',
  'muslim_world_league': 'رابطة العالم الإسلامي',
  'karachi': 'جامعة العلوم الإسلامية - كراتشي',
  'north_america': 'أمريكا الشمالية',
};

ad.CalculationParameters _calcParams(String key) {
  switch (key) {
    case 'umm_al_qura':
      return ad.CalculationMethod.umm_al_qura.getParameters();
    case 'muslim_world_league':
      return ad.CalculationMethod.muslim_world_league.getParameters();
    case 'karachi':
      return ad.CalculationMethod.karachi.getParameters();
    case 'north_america':
      return ad.CalculationMethod.north_america.getParameters();
    default:
      return ad.CalculationMethod.egyptian.getParameters();
  }
}

/// يحسب مواقيت اليوم من الإحداثيات المحفوظة ويضبط الأذان للصلوات الخمس.
Future<bool> autoUpdatePrayerTimes() async {
  final p = await SharedPreferences.getInstance();
  if (!(p.getBool('auto_loc') ?? false)) return false;
  final lat = p.getDouble('loc_lat');
  final lng = p.getDouble('loc_lng');
  if (lat == null || lng == null) return false;
  final now = DateTime.now();
  final pt = ad.PrayerTimes(
    ad.Coordinates(lat, lng),
    ad.DateComponents(now.year, now.month, now.day),
    _calcParams(p.getString('calc_method') ?? 'egyptian'),
  );
  final times = [pt.fajr, pt.dhuhr, pt.asr, pt.maghrib, pt.isha]
      .map((e) => e.toLocal())
      .toList();
  const names = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
  var allOk = true;
  for (var k = 0; k < 5; k++) {
    final id = k + 1;
    final m = times[k].hour * 60 + times[k].minute;
    final ok = await schedule(id, 'صلاة ${names[k]}',
        'حان الآن موعد صلاة ${names[k]}، حيّ على الصلاة',
        TimeOfDay(hour: times[k].hour, minute: times[k].minute),
        sound: await adhanSound(id));
    await p.setInt('rt$id', m);
    await p.setBool('rt${id}on', ok);
    if (!ok) allOk = false;
  }
  return allOk;
}

Future<void> cancelNotif(int id) async {
  try {
    await _np.cancel(id);
  } catch (_) {}
  try {
    await _adhanCh.invokeMethod('cancel', {'id': id});
  } catch (_) {}
}

// ---------------- التطبيق ----------------
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await initNotif();
  } catch (_) {}
  try {
    await autoUpdatePrayerTimes();
  } catch (_) {}
  scheduleWeatherNotifs(); // بدون await حتى لا يتأخر فتح التطبيق
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'المسبحة والأذكار',
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
            useMaterial3: true, colorSchemeSeed: const Color(0xFF0F766E)),
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('المسبحة والأذكار'), centerTitle: true),
      body: Column(children: [
        Expanded(
          child: IndexedStack(index: i, children: const [
            TasbeehPage(),
            PrayerPage(),
            AdhkarPage(),
            WeatherPage(),
          ]),
        ),
        Container(
          width: double.infinity,
          color: cs.secondaryContainer,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(dedication,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13, color: cs.onSecondaryContainer, height: 1.5)),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => i = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.touch_app), label: 'المسبحة'),
          NavigationDestination(
              icon: Icon(Icons.access_time_filled), label: 'الصلاة'),
          NavigationDestination(
              icon: Icon(Icons.wb_twilight), label: 'الأذكار'),
          NavigationDestination(icon: Icon(Icons.cloud), label: 'الطقس'),
        ],
      ),
    );
  }
}

// ---------------- المسبحة ----------------
const dhikrs = [
  'سبحان الله',
  'الحمد لله',
  'الله أكبر',
  'لا إله إلا الله',
  'أستغفر الله',
  'أستغفر الله وأتوب إليه',
  'سبحان الله وبحمده',
  'سبحان الله العظيم',
  'سبحان الله وبحمده سبحان الله العظيم',
  'لا حول ولا قوة إلا بالله',
  'اللهم صل وسلم على نبينا محمد',
  'حسبي الله ونعم الوكيل',
];

class TasbeehPage extends StatefulWidget {
  const TasbeehPage({super.key});
  @override
  State<TasbeehPage> createState() => _TasbeehPageState();
}

class _TasbeehPageState extends State<TasbeehPage> {
  SharedPreferences? p;
  final c = List<int>.filled(dhikrs.length, 0);
  int sel = 0;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((v) {
      p = v;
      if (!mounted) return;
      setState(() {
        for (var k = 0; k < c.length; k++) {
          c[k] = v.getInt('c$k') ?? 0;
        }
        sel = (v.getInt('sel') ?? 0).clamp(0, dhikrs.length - 1);
      });
    });
  }

  int get total => c.fold(0, (a, b) => a + b);

  void tap() {
    HapticFeedback.lightImpact();
    setState(() => c[sel]++);
    p?.setInt('c$sel', c[sel]);
  }

  void resetOne() {
    setState(() => c[sel] = 0);
    p?.setInt('c$sel', 0);
  }

  Future<void> resetAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('تصفير كل الأذكار؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('تصفير')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      for (var k = 0; k < c.length; k++) {
        c[k] = 0;
        p?.setInt('c$k', 0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SizedBox(
        height: 48,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: dhikrs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, k) => ChoiceChip(
            label: Text(c[k] > 0 ? '${dhikrs[k]} · ${c[k]}' : dhikrs[k]),
            selected: sel == k,
            onSelected: (_) {
              setState(() => sel = k);
              p?.setInt('sel', k);
            },
          ),
        ),
      ),
      const SizedBox(height: 20),
      Text(dhikrs[sel],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
      const SizedBox(height: 20),
      Center(
        child: SizedBox(
          width: 230,
          height: 230,
          child: FilledButton(
            onPressed: tap,
            style: FilledButton.styleFrom(shape: const CircleBorder()),
            child: Text('${c[sel]}', style: const TextStyle(fontSize: 64)),
          ),
        ),
      ),
      const SizedBox(height: 20),
      Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(children: [
            Text('سبّحت بهذا الذكر: ${c[sel]} مرة',
                style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 4),
            Text('إجمالي كل الأذكار: $total',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: resetOne,
            icon: const Icon(Icons.refresh),
            label: const Text('إعادة تعيين العدد'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: resetAll,
            icon: const Icon(Icons.delete_sweep),
            label: const Text('تصفير الكل'),
          ),
        ),
      ]),
    ]);
  }
}

// ---------------- التذكيرات ----------------
class ReminderTile extends StatefulWidget {
  final int id;
  final String title, body;
  final bool prayer;
  const ReminderTile(
      {super.key,
      required this.id,
      required this.title,
      required this.body,
      this.prayer = false});
  @override
  State<ReminderTile> createState() => _ReminderTileState();
}

class _ReminderTileState extends State<ReminderTile> {
  int? mins;
  bool on = false;
  String get k => 'rt${widget.id}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        mins = p.getInt(k);
        on = p.getBool('${k}on') ?? false;
      });
    });
  }

  TimeOfDay _t(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60);

  Future<void> _pick() async {
    final t = await showTimePicker(
        context: context, initialTime: mins == null ? TimeOfDay.now() : _t(mins!));
    if (t == null) return;
    await _set(t.hour * 60 + t.minute, true);
  }

  Future<void> _set(int m, bool enable) async {
    var ok = true;
    if (enable) {
      ok = await schedule(widget.id, widget.title, widget.body, _t(m),
          sound: widget.prayer ? await adhanSound(widget.id) : null);
    } else {
      await cancelNotif(widget.id);
    }
    final p = await SharedPreferences.getInstance();
    await p.setInt(k, m);
    await p.setBool('${k}on', enable && ok);
    if (!mounted) return;
    setState(() {
      mins = m;
      on = enable && ok;
    });
    if (enable && !ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(seconds: 10),
          content: Text('تعذّر ضبط التذكير: $lastErr')));
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(on ? Icons.notifications_active : Icons.notifications_none),
          title: Text(widget.title),
          subtitle: Text(
              mins == null ? 'اضغط لتحديد الوقت' : _t(mins!).format(context)),
          onTap: _pick,
          trailing: Switch(
            value: on,
            onChanged: (v) {
              if (v) {
                mins == null ? _pick() : _set(mins!, true);
              } else {
                _set(mins!, false);
              }
            },
          ),
        ),
      );
}

// ---------------- مواعيد الصلاة ----------------
class PrayerPage extends StatefulWidget {
  const PrayerPage({super.key});
  static const names = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
  @override
  State<PrayerPage> createState() => _PrayerPageState();
}

class _PrayerPageState extends State<PrayerPage> {
  bool dua = true;
  bool busy = false;
  bool auto = false;
  bool hasLoc = false;
  String method = 'egyptian';
  int ver = 0;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {
        dua = p.getBool('dua_on') ?? true;
        auto = p.getBool('auto_loc') ?? false;
        hasLoc = p.getDouble('loc_lat') != null;
        method = p.getString('calc_method') ?? 'egyptian';
      });
    });
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(duration: const Duration(seconds: 6), content: Text(t)));
  }

  Future<void> _locate() async {
    setState(() => busy = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _msg('فعّل خدمة الموقع (GPS) من إعدادات الهاتف ثم أعد المحاولة');
        await Geolocator.openLocationSettings();
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied) {
        _msg('لازم تسمح للتطبيق بالوصول للموقع عشان نحدد المواقيت');
        return;
      }
      if (perm == LocationPermission.deniedForever) {
        _msg('الموقع مرفوض نهائيًا، فعّله من إعدادات التطبيق');
        await Geolocator.openAppSettings();
        return;
      }
      Position pos;
      try {
        pos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.low,
            timeLimit: const Duration(seconds: 25));
      } catch (_) {
        final last = await Geolocator.getLastKnownPosition();
        if (last == null) rethrow;
        pos = last;
      }
      final p = await SharedPreferences.getInstance();
      await p.setDouble('loc_lat', pos.latitude);
      await p.setDouble('loc_lng', pos.longitude);
      await p.setBool('auto_loc', true);
      final ok = await autoUpdatePrayerTimes();
      if (!mounted) return;
      setState(() {
        auto = true;
        hasLoc = true;
        ver++;
      });
      _msg(ok
          ? 'تم ضبط مواقيت الصلاة حسب موقعك'
          : 'تم حساب المواقيت لكن تعذّر ضبط بعض التنبيهات: $lastErr');
    } catch (e) {
      _msg('تعذّر تحديد الموقع: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _setAuto(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('auto_loc', v);
    if (v) await autoUpdatePrayerTimes();
    if (!mounted) return;
    setState(() {
      auto = v;
      ver++;
    });
  }

  Future<void> _setMethod(String? v) async {
    if (v == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString('calc_method', v);
    if (auto) await autoUpdatePrayerTimes();
    if (!mounted) return;
    setState(() {
      method = v;
      ver++;
    });
  }

  Future<void> _toggleDua(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('dua_on', v);
    for (var k = 0; k < PrayerPage.names.length; k++) {
      final id = k + 1;
      final m = p.getInt('rt$id');
      if (m != null && (p.getBool('rt${id}on') ?? false)) {
        await schedule(id, 'صلاة ${PrayerPage.names[k]}',
            'حان الآن موعد صلاة ${PrayerPage.names[k]}، حيّ على الصلاة',
            TimeOfDay(hour: m ~/ 60, minute: m % 60),
            sound: await adhanSound(id));
      }
    }
    if (mounted) setState(() => dua = v);
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('حدّد موقعك ليحسب التطبيق مواقيت الصلاة تلقائيًا، أو أدخل كل موعد بنفسك، وسيشغّل التطبيق الأذان في وقته يوميًا.',
              style: TextStyle(fontSize: 16, height: 1.6)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : _locate,
                    icon: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                    label: Text(busy ? 'جارٍ تحديد الموقع...' : 'تحديد المواقيت من موقعي'),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: method,
                  decoration: const InputDecoration(
                      labelText: 'طريقة الحساب', border: OutlineInputBorder()),
                  items: [
                    for (final e in prayerMethods.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: _setMethod,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تحديث المواقيت تلقائيًا كل يوم'),
                  subtitle: const Text('عند فتح التطبيق، حسب آخر موقع محفوظ'),
                  value: auto,
                  onChanged: hasLoc ? _setAuto : null,
                ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.volunteer_activism),
              title: const Text('تشغيل الدعاء بعد الأذان'),
              value: dua,
              onChanged: _toggleDua,
            ),
          ),
          for (var k = 0; k < PrayerPage.names.length; k++)
            ReminderTile(
              key: ValueKey('t${k}_$ver'),
              id: k + 1,
              prayer: true,
              title: 'صلاة ${PrayerPage.names[k]}',
              body: 'حان الآن موعد صلاة ${PrayerPage.names[k]}، حيّ على الصلاة',
            ),
        ],
      );
}

// ---------------- أذكار الصباح والمساء ----------------
class Z {
  final String t;
  final int n;
  const Z(this.t, this.n);
}

const _both = [
  Z('اللهم أنت ربي لا إله إلا أنت، خلقتني وأنا عبدك، وأنا على عهدك ووعدك ما استطعت، أعوذ بك من شر ما صنعت، أبوء لك بنعمتك علي، وأبوء بذنبي فاغفر لي فإنه لا يغفر الذنوب إلا أنت.', 1),
  Z('بسم الله الذي لا يضر مع اسمه شيء في الأرض ولا في السماء وهو السميع العليم.', 3),
  Z('رضيت بالله ربًا، وبالإسلام دينًا، وبمحمد صلى الله عليه وسلم نبيًا.', 3),
  Z('اللهم عافني في بدني، اللهم عافني في سمعي، اللهم عافني في بصري، لا إله إلا أنت.', 3),
  Z('حسبي الله لا إله إلا هو عليه توكلت وهو رب العرش العظيم.', 7),
  Z('سبحان الله وبحمده.', 100),
  Z('أستغفر الله وأتوب إليه.', 100),
  Z('لا إله إلا الله وحده لا شريك له، له الملك وله الحمد وهو على كل شيء قدير.', 10),
  Z('اللهم صل وسلم على نبينا محمد.', 10),
];

const _head = [
  Z('اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ ۚ لَا تَأْخُذُهُ سِنَةٌ وَلَا نَوْمٌ ۚ لَهُ مَا فِي السَّمَاوَاتِ وَمَا فِي الْأَرْضِ ۗ مَن ذَا الَّذِي يَشْفَعُ عِندَهُ إِلَّا بِإِذْنِهِ ۚ يَعْلَمُ مَا بَيْنَ أَيْدِيهِمْ وَمَا خَلْفَهُمْ ۖ وَلَا يُحِيطُونَ بِشَيْءٍ مِّنْ عِلْمِهِ إِلَّا بِمَا شَاءَ ۚ وَسِعَ كُرْسِيُّهُ السَّمَاوَاتِ وَالْأَرْضَ ۖ وَلَا يَئُودُهُ حِفْظُهُمَا ۚ وَهُوَ الْعَلِيُّ الْعَظِيمُ', 1),
  Z('قُلْ هُوَ اللَّهُ أَحَدٌ ۝ اللَّهُ الصَّمَدُ ۝ لَمْ يَلِدْ وَلَمْ يُولَدْ ۝ وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ', 3),
  Z('قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ ۝ مِن شَرِّ مَا خَلَقَ ۝ وَمِن شَرِّ غَاسِقٍ إِذَا وَقَبَ ۝ وَمِن شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ ۝ وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ', 3),
  Z('قُلْ أَعُوذُ بِرَبِّ النَّاسِ ۝ مَلِكِ النَّاسِ ۝ إِلَٰهِ النَّاسِ ۝ مِن شَرِّ الْوَسْوَاسِ الْخَنَّاسِ ۝ الَّذِي يُوَسْوِسُ فِي صُدُورِ النَّاسِ ۝ مِنَ الْجِنَّةِ وَالنَّاسِ', 3),
];

final morningZ = [
  ..._head,
  const Z('اللهم بك أصبحنا وبك أمسينا وبك نحيا وبك نموت وإليك النشور.', 1),
  ..._both,
];

final eveningZ = [
  ..._head,
  const Z('اللهم بك أمسينا وبك أصبحنا وبك نحيا وبك نموت وإليك المصير.', 1),
  const Z('أعوذ بكلمات الله التامات من شر ما خلق.', 3),
  ..._both,
];

class AdhkarPage extends StatefulWidget {
  const AdhkarPage({super.key});
  @override
  State<AdhkarPage> createState() => _AdhkarPageState();
}

class _AdhkarPageState extends State<AdhkarPage> {
  bool morning = true;
  late final Map<bool, List<int>> rem = {
    true: morningZ.map((e) => e.n).toList(),
    false: eveningZ.map((e) => e.n).toList(),
  };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final list = morning ? morningZ : eveningZ;
    final r = rem[morning]!;
    return ListView(padding: const EdgeInsets.all(16), children: [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
              value: true, label: Text('أذكار الصباح'), icon: Icon(Icons.wb_sunny)),
          ButtonSegment(
              value: false,
              label: Text('أذكار المساء'),
              icon: Icon(Icons.nights_stay)),
        ],
        selected: {morning},
        onSelectionChanged: (s) => setState(() => morning = s.first),
      ),
      const SizedBox(height: 12),
      ReminderTile(
        key: ValueKey(morning),
        id: morning ? 10 : 11,
        title: morning ? 'تذكير أذكار الصباح' : 'تذكير أذكار المساء',
        body: morning
            ? 'حان وقت أذكار الصباح، لا تنسَ وِردك'
            : 'حان وقت أذكار المساء، لا تنسَ وِردك',
      ),
      const SizedBox(height: 8),
      const Text('اضغط على الذكر لتنقص عدّاده.',
          style: TextStyle(fontSize: 14)),
      const SizedBox(height: 8),
      for (var k = 0; k < list.length; k++)
        Card(
          color: r[k] == 0 ? cs.primaryContainer : null,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: r[k] == 0
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    setState(() => r[k]--);
                  },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(list[k].t,
                        style: const TextStyle(fontSize: 19, height: 1.9)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Text('التكرار: ${list[k].n}'),
                      const Spacer(),
                      r[k] == 0
                          ? Icon(Icons.check_circle, color: cs.primary)
                          : CircleAvatar(
                              radius: 16, child: Text('${r[k]}')),
                    ]),
                  ]),
            ),
          ),
        ),
      const SizedBox(height: 8),
      FilledButton.tonalIcon(
        onPressed: () => setState(() {
          rem[morning] = list.map((e) => e.n).toList();
        }),
        icon: const Icon(Icons.refresh),
        label: const Text('إعادة تعيين الأذكار'),
      ),
    ]);
  }
}
