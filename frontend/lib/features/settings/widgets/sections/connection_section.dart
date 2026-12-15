import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/features/settings/widgets/settings_section.dart';
import 'package:frontend/features/settings/widgets/url_dialog.dart';

/// "Verbinding"-sectie (altijd zichtbaar): backend-URL instellen en
/// testen. De URL wordt centraal bewaard in [ApiConfig] (de enige plek
/// voor de server-URL, conform AGENTS.md).
class ConnectionSection extends StatefulWidget {
  const ConnectionSection({super.key});

  @override
  State<ConnectionSection> createState() => _ConnectionSectionState();
}

class _ConnectionSectionState extends State<ConnectionSection> {
  bool _checking = false;
  bool _checkOk = false;
  String? _checkMessage;

  Future<void> _editServerUrl() async {
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    final saved = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => UrlDialog(initial: ApiConfig.baseUrl),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _testConnection() async {
    setState(() {
      _checking = true;
      _checkMessage = null;
    });

    // `GET {baseUrl}/actuator/health` — de gateway exposeert `health`
    // (zie `application.yml` → management.endpoints.web.exposure.include).
    String message;
    bool ok;
    try {
      final response = await http
          .get(ApiConfig.uriFor('/actuator/health'))
          .timeout(const Duration(seconds: 5));
      ok = response.statusCode == 200;
      message = ok
          ? 'Gateway bereikbaar.'
          : 'HTTP ${response.statusCode} — gateway reageert niet zoals verwacht.';
    } on TimeoutException {
      ok = false;
      message = 'Timeout — gateway reageert niet op ${ApiConfig.baseUrl}.';
    } catch (e) {
      ok = false;
      message = 'Onbereikbaar (${e.runtimeType}). Draait de stack? (infra/docker compose up)';
    }

    if (!mounted) return;
    setState(() {
      _checking = false;
      _checkOk = ok;
      _checkMessage = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Verbinding',
      children: [
        const Divider(height: 1, indent: 16),
        SettingsTile(
          icon: Icons.dns_outlined,
          label: 'Server-URL (gateway)',
          subtitle: 'Alles loopt via de gateway — geen losse service-URLs',
          value: ApiConfig.baseUrl,
          onTap: _editServerUrl,
        ),
        const Divider(height: 1, indent: 16),
        SettingsTile(
          icon: _checking
              ? Icons.hourglass_top
              : (_checkOk ? Icons.check_circle_outline : Icons.wifi_tethering),
          label: 'Verbinding testen',
          subtitle: _checkMessage ?? 'Pingt GET /actuator/health op de gateway',
          trailing: _checking
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _checking ? null : _testConnection,
        ),
      ],
    );
  }
}
