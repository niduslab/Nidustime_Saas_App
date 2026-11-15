import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';

const _playStoreUrl = 'https://play.google.com/store/apps/details?id=com.niduslab.nexa'; // placeholder until Nexa is published

/// Asks the backend for a one-time code and hands it to the Nexa app (nexa://sso).
Future<void> openNexa(BuildContext context, ApiClient api, String tenant) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final res = await api.post('auth/nexa-handoff');
    final code = res is Map ? res['code']?.toString() : null;
    if (code == null || code.isEmpty) throw ApiException('Could not start Nexa sign-in.');
    final uri = Uri(scheme: 'nexa', host: 'sso', queryParameters: {'tenant': tenant, 'code': code});
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!launched && context.mounted) await _notInstalled(context);
  } on ApiException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('Could not open Nexa. Please try again.')));
  }
}

Future<void> _notInstalled(BuildContext context) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Nexa isn't installed"),
        content: const Text('Install the Nexa app to chat with your team, then tap Open Nexa again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(_playStoreUrl), mode: LaunchMode.externalApplication);
            },
            child: const Text('Get Nexa'),
          ),
        ],
      ),
    );
