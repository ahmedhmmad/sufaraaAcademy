import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../core/recording_day.dart';
import '../theme/brand.dart';
import 'common.dart';

String _students(int n) => switch (n) {
      1 => 'طالب واحد',
      2 => 'طالبان',
      <= 10 => '$n طلاب',
      _ => '$n طالباً',
    };

/// الجلسة عبرت منتصف الليل: الرصد يكمل يوم أمس (الافتراضي)، وللمعلم أن يبدأ اليوم الجديد. لا يظهر في غير ذلك.
class NightSessionCard extends ConsumerWidget {
  const NightSessionCard({super.key, required this.day});

  /// teacherDay من LocalViews
  final Map<String, dynamic> day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = day['night_remaining'] as int?;
    final date = parseDate(day['date']);
    final today = parseDate(day['today']);
    if (left == null || date == null || today == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: CardBox(
        color: Brand.goldSoft,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.nightlight_outlined, color: Brand.goldText),
            const SizedBox(width: 10),
            Expanded(child: Text('تُكمل رصد ${arabicDay(date)}', style: const TextStyle(color: Brand.navy, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 6),
          Text(
            '${left == 0 ? 'اكتمل رصد طلابه.' : 'بقي ${_students(left)}.'} ما تسجّله يُحفظ على هذا اليوم حتى $dayCutoffHour:00 فجراً.',
            style: const TextStyle(color: Brand.ink, fontSize: 13, height: 1.6),
          ),
          const SizedBox(height: 10),
          OutlineBtn(label: 'ابدأ ${arabicDay(today)}', height: 44, onPressed: () => ref.read(recordingDayProvider.notifier).choose(today)),
        ]),
      ),
    );
  }
}
