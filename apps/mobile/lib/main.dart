import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/errors.dart';
import 'core/mobile_health.dart';
import 'core/profile_gate.dart';
import 'core/providers.dart';
import 'core/quran.dart';
import 'core/sync.dart';
import 'features/shell/system_screens.dart';
import 'theme/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MobileHealth.install();
  runApp(const ProviderScope(child: _Bootstrap()));
}

class _Bootstrap extends ConsumerStatefulWidget {
  const _Bootstrap();
  @override
  ConsumerState<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends ConsumerState<_Bootstrap>
    with WidgetsBindingObserver {
  AppConfig? policy;
  bool failed = false, checking = false, ready = false, draining = false;
  String? deferred;
  Future<void>? assets;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(check());
    timer = Timer.periodic(const Duration(minutes: 15), (_) => check());
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  Future<void> check() async {
    if (checking || !mounted) return;
    checking = true;
    try {
      AppConfig? fresh;
      final config = AppConfig.load(
        onFresh: (value) {
          fresh = value;
          if (mounted && !checking) unawaited(apply(value));
        },
      );
      assets ??= Future.wait([ErrorDictionary.load(), Quran.load()])
          .then((_) {});
      final c = await config;
      if (!ready && !c.maintenance) {
        try {
          Supabase.instance.client;
        } catch (_) {
          await Supabase.initialize(
            url: c.supabaseUrl,
            publishableKey: c.anonKey,
            headers: sessionRoleHeaders,
          );
        }
        await assets;
        await loadProfileGate();
        ready = true;
      }
      if (!mounted) return;
      checking = false;
      await apply(fresh ?? c);
    } catch (_) {
      checking = false;
      if (mounted && policy == null) {
        setState(() {
          failed = true;
          assets = null;
        });
      }
    }
  }

  int generation = 0;
  Future<void> apply(AppConfig c) async {
    if (!mounted) return;
    if (!ready && !c.maintenance) {
      unawaited(check());
      return;
    }
    final token = ++generation;
    bool pending = false;
    if (c.updateRequired &&
        ready &&
        !c.maintenance &&
        ref.read(currentUidProvider) != null) {
      try {
        final store = await ref.read(storeProvider.future);
        if (!mounted || token != generation) return;
        if (store != null && (await store.counts()).queued > 0) {
          pending = true;
          if (mounted && token == generation) {
            unawaited(_drain(token));
          }
        }
      } catch (_) {
        pending = true;
      }
    }
    if (mounted && token == generation) {
      setState(() {
        policy = c;
        failed = false;
        draining = pending;
      });
    }
  }

  Future<void> _drain(int token) async {
    try {
      await ref.read(syncProvider.notifier).syncNow();
      if (!mounted || token != generation) return;
      final store = await ref.read(storeProvider.future);
      if (store != null &&
          (await store.counts()).queued == 0 &&
          mounted &&
          token == generation) {
        setState(() => draining = false);
      }
    } catch (_) {
      /* Keep the encrypted queue and the retry action. */
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = policy;
    Widget system(SystemState s, [String details = '']) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: SystemScreen(state: s, onRetry: check, details: details),
      ),
    );
    if (c == null) {
      return system(failed ? SystemState.offline : SystemState.loading);
    }
    if (c.maintenance) return system(SystemState.maintenance, c.notice);
    if (c.updateRequired) {
      return system(
        SystemState.updateRequired,
        draining
            ? 'توجد عمليات لم نتمكن من تأكيد إرسالها. اتصل بالإنترنت وأعد المحاولة. التحديث يحتفظ بالطابور، فلا تحذف التطبيق.'
            : c.notes,
      );
    }
    return SufaraaApp(
      banner: Platform.isAndroid && c.optional && deferred != c.latest
          ? MaterialAppBanner(
              text: 'يتوفر الإصدار ${c.latest}  ${c.notes}',
              onLater: () => setState(() => deferred = c.latest),
            )
          : null,
    );
  }
}

class MaterialAppBanner extends StatelessWidget {
  const MaterialAppBanner({super.key, required this.text, this.onLater});
  final String text;
  final VoidCallback? onLater;
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Material(
      color: const Color(0xfffff3d7),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            const SizedBox(width: 12),
            Expanded(
              child: Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
            TextButton(
              onPressed: () => openStore(context),
              child: const Text('تحديث'),
            ),
            if (onLater != null)
              TextButton(onPressed: onLater, child: const Text('لاحقًا')),
          ],
        ),
      ),
    ),
  );
}
