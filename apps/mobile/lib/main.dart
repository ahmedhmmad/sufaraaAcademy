import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/errors.dart';
import 'core/quran.dart';
import 'features/shell/system_screens.dart';
import 'theme/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([ErrorDictionary.load(), Quran.load()]);
  runApp(const ProviderScope(child: _Bootstrap()));
}

/// يقرأ /api/v1/config (D1) ثم يهيّئ Supabase، أو يعرض حالة النظام المناسبة.
class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  late Future<AppConfig> _config = _init();

  Future<AppConfig> _init() async {
    // المحفوظ فوراً والتحديث في الخلفية؛ إن تغيّرت حالة الصيانة أو النسخة الدنيا (بدءاً أو انتهاءً) يُعاد التهيؤ
    // بالإعداد الجديد (صار المحفوظ). ما حُفظ في الطابور باقٍ، وما لم يُحفظ في الشاشة قد يضيع عند ظهور الصيانة.
    AppConfig? cached;
    final config = await AppConfig.load(onFresh: (fresh) {
      final c = cached;
      if (c == null || !mounted) return;
      if (fresh.updateRequired != c.updateRequired || fresh.maintenance != c.maintenance) setState(() => _config = _init());
    });
    cached = config;
    if (!config.updateRequired && !config.maintenance) {
      try {
        Supabase.instance.client;
      } catch (_) {
        // التطبيق للمعلم: الخادم يحصر صلاحيات الجلسة بدور المعلم (D185 (7))
        await Supabase.initialize(url: config.supabaseUrl, publishableKey: config.anonKey, headers: sessionRoleHeaders);
      }
    }
    return config;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppConfig>(
        future: _config,
        builder: (context, snap) {
          Widget system(SystemState s) => MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: buildTheme(),
                builder: (_, _) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: SystemScreen(state: s, onRetry: () => setState(() => _config = _init())),
                ),
              );
          if (snap.hasError) return system(SystemState.offline);
          if (!snap.hasData) return system(SystemState.loading);
          final c = snap.data!;
          if (c.updateRequired) return system(SystemState.updateRequired);
          if (c.maintenance) return system(SystemState.maintenance);
          return const SufaraaApp();
        },
      );
}
