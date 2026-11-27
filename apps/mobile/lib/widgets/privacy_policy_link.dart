import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

class PrivacyPolicyLink extends StatelessWidget {
  const PrivacyPolicyLink({super.key});

  static final _policyUrl = Uri.https('app.sufaraaalquran.com', '/privacy');

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () async {
        final opened = await launchUrl(_policyUrl, mode: LaunchMode.externalApplication);
        if (!opened && context.mounted) {
          showToast(context, 'تعذّر فتح سياسة الخصوصية', error: true);
        }
      },
      child: const Text('سياسة الخصوصية وحذف الحساب'),
    );
  }
}
