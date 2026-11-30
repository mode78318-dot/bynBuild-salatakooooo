import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- الموقع ----------
/// يحدد الموقع ويحفظه. يرجع null عند النجاح أو رسالة الخطأ.
Future<String?> locateAndSave() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      await Geolocator.openLocationSettings();
      return 'فعّل خدمة الموقع (GPS) من إعدادات الهاتف ثم أعد المحاولة';
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied) {
      return 'لازم تسمح للتطبيق بالوصول للموقع';
    }
    if (perm == LocationPermission.deniedForever) {
      await Geolocator.openAppSettings();
      return 'الموقع مرفوض نهائيًا، فعّله من إعدادات التطبيق';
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
    return null;
  } catch (e) {
    return 'تعذّر تحديد الموقع: $e';
  }
}

// ---------- رموز الطقس (Open-Meteo WMO) ----------
String wxText(int c) {
  if (c == 0) return 'سماء صافية';
  if (c == 1) return 'صافٍ غالبًا';
  if (c == 2) return 'غائم جزئيًا';
  if (c == 3) return 'غائم';
  if (c == 45 || c == 48) return 'ضباب';
  if (c >= 51 && c <= 57) return 'رذاذ';
  if (c == 61 || c == 63 || c == 80 || c == 81) return 'مطر';
  if (c == 65 || c == 82) return 'مطر غزير';
  if (c == 66 || c == 67) return 'مطر متجمد';
  if (c >= 71 && c <= 77 || c == 85 || c == 86) return 'ثلج';
  if (c >= 95) return 'عاصفة رعدية';
  return 'متقلب';
}

IconData wxIcon(int c) {
  if (c == 0 || c == 1) return Icons.wb_sunny;
  if (c == 2) return Icons.wb_cloudy_outlined;
  if (c == 3) return Icons.cloud;
  if (c == 45 || c == 48) return Icons.blur_on;
  if (c >= 51 && c <= 67 || c >= 80 && c <= 82) return Icons.water_drop;
  if (c >= 71 && c <= 77 || c == 85 || c == 86) return Icons.ac_unit;
  if (c >= 95) return Icons.flash_on;
  return Icons.cloud_queue;
}

const _days = {
  1: 'الاثنين',
  2: 'الثلاثاء',
  3: 'الأربعاء',
  4: 'الخميس',
  5: 'الجمعة',
  6: 'السبت',
  7: 'الأحد',
};

// ---------- النصائح ----------
List<String> buildTips(Map<String, dynamic> d) {
  final cur = d['current'] as Map<String, dynamic>;
  final daily = d['daily'] as Map<String, dynamic>;
  final tips = tipsFor(
    feels: (cur['apparent_temperature'] as num).toDouble(),
    wind: (cur['wind_speed_10m'] as num).toDouble(),
    code: (cur['weather_code'] as num).toInt(),
    maxT: (daily['temperature_2m_max'][0] as num).toDouble(),
    minT: (daily['temperature_2m_min'][0] as num).toDouble(),
    rain: ((daily['precipitation_probability_max'][0] ?? 0) as num).toInt(),
    dayCode: (daily['weather_code'][0] as num).toInt(),
  );
  tips.add('🤲 لا تنسَ أذكار الصباح والمساء، وقل «بسم الله» عند الخروج من البيت.');
  return tips;
}

List<String> tipsFor({
  required double feels,
  required double wind,
  required int code,
  required double maxT,
  required double minT,
  required int rain,
  required int dayCode,
}) {
  final tips = <String>[];
  if (rain >= 50 || (code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
    tips.add('☔ احتمال المطر اليوم $rain٪ — خد معاك شمسية أو جاكيت ضد المطر، وانتبه من الأرض الزلقة.');
  } else if (rain >= 30) {
    tips.add('🌦️ فيه احتمال مطر خفيف ($rain٪)، فالأفضل تحمل شمسية صغيرة.');
  }
  if (feels <= 3) {
    tips.add('🥶 الجو شديد البرودة (الإحساس ${feels.round()}°) — البس طبقات تدفئة وقفازات وطاقية، ولا تخرج بملابس خفيفة.');
  } else if (feels <= 10) {
    tips.add('🧥 الجو بارد (الإحساس ${feels.round()}°) — البس جاكيت تقيل وشال، وخلّي رقبتك مغطاة.');
  } else if (feels <= 16) {
    tips.add('🧣 الجو منعش لكن بارد شوية — جاكيت خفيف أو بلوفر يكفي.');
  } else if (feels >= 32) {
    tips.add('🥵 الجو حار جدًا — اشرب ماء كتير وتجنّب الشمس وقت الظهر، والبس قطن خفيف.');
  } else if (feels >= 26) {
    tips.add('😎 الجو دافئ — البس خفيف واشرب ماء، ولا تنسى واقي الشمس.');
  }
  if (maxT - minT >= 10) {
    tips.add('🌡️ الفرق بين الصغرى (${minT.round()}°) والعظمى (${maxT.round()}°) كبير اليوم — البس طبقات تقدر تخلعها وتلبسها حسب الوقت، وده يحميك من نزلات البرد.');
  }
  if (wind >= 40) {
    tips.add('💨 رياح قوية (${wind.round()} كم/س) — انتبه في الشارع وتجنب الوقوف تحت الأشجار واللوحات.');
  } else if (wind >= 25) {
    tips.add('🌬️ الرياح نشطة (${wind.round()} كم/س) — الإحساس بالبرد هيكون أعلى من درجة الحرارة.');
  }
  if (code == 45 || code == 48) {
    tips.add('🌫️ ضباب — الرؤية قليلة، خد بالك في السواقة أو عبور الطريق.');
  }
  if ((code >= 71 && code <= 77) || code == 85 || code == 86 || (dayCode >= 71 && dayCode <= 77)) {
    tips.add('❄️ ثلج متوقع — البس حذاء بنعل مانع للانزلاق وسيب وقت زيادة للمواصلات.');
  }
  if (code >= 95 || dayCode >= 95) {
    tips.add('⛈️ عاصفة رعدية محتملة — تجنب الأماكن المفتوحة والأشجار العالية أثناء البرق.');
  }
  if ((code == 0 || code == 1) && feels > 12 && rain < 30) {
    tips.add('🌞 جو حلو للمشي والخروج — فرصة تاخد جرعة هوا وشمس (فيتامين د مهم في الشتاء الإيطالي).');
  }
  if (tips.isEmpty) {
    tips.add('✅ الجو معتدل اليوم، ولا فيه تحذيرات خاصة. استمتع بيومك.');
  }
  return tips;
}

// ---------- الصفحة ----------
class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key});
  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage> {
  Map<String, dynamic>? data;
  bool wxOn = false;
  int wxMin = 7 * 60;
  bool busy = false;
  String? error;
  String? stamp;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final p = await SharedPreferences.getInstance();
    wxOn = p.getBool('wxn_on') ?? false;
    wxMin = p.getInt('wxn_min') ?? 7 * 60;
    final cached = p.getString('wx_json');
    if (cached != null) {
      try {
        data = jsonDecode(cached) as Map<String, dynamic>;
        stamp = p.getString('wx_time');
      } catch (_) {}
      if (mounted) setState(() {});
    }
    if (p.getDouble('loc_lat') != null) await _refresh();
  }

  Future<void> _locateAndRefresh() async {
    setState(() {
      busy = true;
      error = null;
    });
    final err = await locateAndSave();
    if (err != null) {
      if (mounted) {
        setState(() {
          busy = false;
          error = err;
        });
      }
      return;
    }
    await _refresh();
  }

  Future<void> _setWxOn(bool v) async {
    final p = await SharedPreferences.getInstance();
    if (v && p.getDouble('loc_lat') == null) {
      setState(() => error = 'حدّد موقعك أولًا بزر التحديث ثم فعّل التنبيه');
      return;
    }
    await p.setBool('wxn_on', v);
    if (!mounted) return;
    setState(() => wxOn = v);
    await scheduleWeatherNotifs();
  }

  Future<void> _pickWxTime() async {
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: wxMin ~/ 60, minute: wxMin % 60));
    if (t == null) return;
    final p = await SharedPreferences.getInstance();
    wxMin = t.hour * 60 + t.minute;
    await p.setInt('wxn_min', wxMin);
    if (mounted) setState(() {});
    if (wxOn) await scheduleWeatherNotifs();
  }

  Future<void> _refresh() async {
    final p = await SharedPreferences.getInstance();
    final lat = p.getDouble('loc_lat');
    final lng = p.getDouble('loc_lng');
    if (lat == null || lng == null) {
      if (mounted) setState(() => error = 'حدّد موقعك أولًا');
      return;
    }
    if (mounted) {
      setState(() {
        busy = true;
        error = null;
      });
    }
    try {
      final uri = Uri.parse('https://api.open-meteo.com/v1/forecast'
          '?latitude=$lat&longitude=$lng'
          '&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m'
          '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max'
          '&forecast_days=4&timezone=auto');
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      client.close();
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final j = jsonDecode(body) as Map<String, dynamic>;
      final now = DateTime.now();
      final t =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      await p.setString('wx_json', body);
      await p.setString('wx_time', t);
      if (!mounted) return;
      setState(() {
        data = j;
        stamp = t;
      });
      scheduleWeatherNotifs();
    } catch (e) {
      if (mounted) {
        setState(() => error = data == null
            ? 'تعذّر جلب الطقس، تأكد من الإنترنت ($e)'
            : 'تعذّر التحديث، يتم عرض آخر بيانات محفوظة');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = data;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : _locateAndRefresh,
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location),
              label: Text(busy ? 'جارٍ التحميل...' : 'تحديث الطقس من موقعي'),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: TextStyle(color: cs.error)),
            ),
          if (d == null && error == null)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text('اضغط الزر لتحديد موقعك وعرض حالة الطقس والنصائح.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, height: 1.6)),
            ),
          if (d != null) ..._content(d, cs),
        ],
      ),
    );
  }

  List<Widget> _content(Map<String, dynamic> d, ColorScheme cs) {
    final cur = d['current'] as Map<String, dynamic>;
    final daily = d['daily'] as Map<String, dynamic>;
    final code = (cur['weather_code'] as num).toInt();
    final tz = (d['timezone'] ?? '').toString();
    final times = (daily['time'] as List).cast<String>();
    return [
      const SizedBox(height: 12),
      Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            if (tz.isNotEmpty)
              Text(tz.split('/').last.replaceAll('_', ' '),
                  style: TextStyle(color: cs.onPrimaryContainer)),
            const SizedBox(height: 8),
            Icon(wxIcon(code), size: 64, color: cs.onPrimaryContainer),
            Text('${(cur['temperature_2m'] as num).round()}°',
                style: TextStyle(
                    fontSize: 56,
                    fontWeight: FontWeight.bold,
                    color: cs.onPrimaryContainer)),
            Text(wxText(code),
                style: TextStyle(fontSize: 20, color: cs.onPrimaryContainer)),
            const SizedBox(height: 8),
            Text(
                'الإحساس ${(cur['apparent_temperature'] as num).round()}° • '
                'الرياح ${(cur['wind_speed_10m'] as num).round()} كم/س • '
                'الرطوبة ${(cur['relative_humidity_2m'] as num).round()}٪',
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onPrimaryContainer)),
            if (stamp != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('آخر تحديث $stamp',
                    style: TextStyle(
                        fontSize: 12, color: cs.onPrimaryContainer)),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          for (var i = 0; i < times.length; i++)
            ListTile(
              leading: Icon(wxIcon((daily['weather_code'][i] as num).toInt())),
              title: Text(i == 0
                  ? 'اليوم'
                  : i == 1
                      ? 'غدًا'
                      : _days[DateTime.parse(times[i]).weekday] ?? times[i]),
              subtitle: Text(
                  '${wxText((daily['weather_code'][i] as num).toInt())} • مطر ${((daily['precipitation_probability_max'][i] ?? 0) as num).round()}٪'),
              trailing: Text(
                  '${(daily['temperature_2m_max'][i] as num).round()}° / ${(daily['temperature_2m_min'][i] as num).round()}°',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active),
            title: const Text('تنبيه صباحي بنصيحة الطقس'),
            subtitle: const Text('يتحدّث من التوقعات كل ما تفتح التطبيق'),
            value: wxOn,
            onChanged: _setWxOn,
          ),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('وقت التنبيه'),
            trailing: Text(
                TimeOfDay(hour: wxMin ~/ 60, minute: wxMin % 60).format(context)),
            onTap: _pickWxTime,
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Text('نصائح اليوم',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold)),
      for (final t in buildTips(d))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(t, style: const TextStyle(fontSize: 16, height: 1.6)),
          ),
        ),
    ];
  }
}

// ---------- تنبيه الطقس الصباحي ----------
final _wnp = FlutterLocalNotificationsPlugin();
const _wxIdBase = 100;
const _wxDays = 7;

Future<Map<String, dynamic>> _fetchDaily(double lat, double lng) async {
  final uri = Uri.parse('https://api.open-meteo.com/v1/forecast'
      '?latitude=$lat&longitude=$lng'
      '&daily=weather_code,temperature_2m_max,temperature_2m_min,'
      'apparent_temperature_max,apparent_temperature_min,'
      'precipitation_probability_max,wind_speed_10m_max'
      '&forecast_days=$_wxDays&timezone=auto');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await client.getUrl(uri);
    final res = await req.close().timeout(const Duration(seconds: 15));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close();
  }
}

/// يجدول تنبيهات الأيام السبعة القادمة بنصيحة الطقس. يُستدعى عند فتح
/// التطبيق وعند تغيير الإعدادات لتبقى التوقعات محدّثة.
Future<void> scheduleWeatherNotifs() async {
  try {
    final p = await SharedPreferences.getInstance();
    for (var i = 0; i < _wxDays; i++) {
      await _wnp.cancel(_wxIdBase + i);
    }
    if (!(p.getBool('wxn_on') ?? false)) return;
    final lat = p.getDouble('loc_lat');
    final lng = p.getDouble('loc_lng');
    if (lat == null || lng == null) return;
    final mins = p.getInt('wxn_min') ?? 7 * 60;
    final d = await _fetchDaily(lat, lng);
    final daily = d['daily'] as Map<String, dynamic>;
    final times = (daily['time'] as List).cast<String>();
    final now = tz.TZDateTime.now(tz.local);
    for (var i = 0; i < times.length; i++) {
      final day = DateTime.parse(times[i]);
      final when = tz.TZDateTime(
          tz.local, day.year, day.month, day.day, mins ~/ 60, mins % 60);
      if (!when.isAfter(now)) continue;
      num n(String k) => (daily[k][i] ?? 0) as num;
      final maxT = n('temperature_2m_max').toDouble();
      final minT = n('temperature_2m_min').toDouble();
      final code = n('weather_code').toInt();
      final tips = tipsFor(
        feels: (n('apparent_temperature_max').toDouble() +
                n('apparent_temperature_min').toDouble()) /
            2,
        wind: n('wind_speed_10m_max').toDouble(),
        code: code,
        maxT: maxT,
        minT: minT,
        rain: n('precipitation_probability_max').toInt(),
        dayCode: code,
      );
      final body = tips.take(2).join('\n');
      await _wnp.zonedSchedule(
        _wxIdBase + i,
        'طقس اليوم: ${wxText(code)} ${maxT.round()}° / ${minT.round()}°',
        body,
        when,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'ch_weather',
            'نصائح الطقس',
            channelDescription: 'نصيحة الطقس الصباحية',
            importance: Importance.high,
            priority: Priority.high,
            styleInformation: BigTextStyleInformation(body),
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  } catch (_) {}
}
