import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_text_field.dart';

/// Dialog om de gateway-URL te wijzigen: veld, live-validatie,
/// "Opslaan" (schrijft naar [ApiConfig] + [SharedPreferencesAsync]).
class UrlDialog extends StatefulWidget {
  const UrlDialog({super.key, required this.initial});

  final String initial;

  @override
  State<UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<UrlDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    if (!ApiConfig.isValidBaseUrl(value ?? '')) {
      return 'Voer een geldige URL in, bijv. http://localhost:8080';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Bottom sheet in plaats van AlertDialog (Android): met het open
    // toetsenbord blijft [AppFormSheet] binnen het zichtbare venster,
    // een dialog zou vastschuiven.
    return AppFormSheet(
      title: 'Server-URL (gateway)',
      subtitle:
          'Alle requests gaan via deze gateway. Lokaal default: '
          '${ApiConfig.defaultBaseUrl}',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuleren'),
        ),
        FilledButton(
          onPressed: () {
            final error = _validate(_controller.text);
            if (error != null) {
              setState(() => _error = error);
              return;
            }
            ApiConfig.setBaseUrl(_controller.text);
            Navigator.of(context).pop(true);
          },
          child: const Text('Opslaan'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _controller,
            label: 'Gateway-URL',
            icon: Icons.link,
            keyboardType: TextInputType.url,
            helper: 'Bijv. http://192.168.1.50:8080 of de tunnel-URL',
            error: _error,
            onChanged: (value) {
              if (_error != null) setState(() => _error = _validate(value));
            },
          ),
        ],
      ),
    );
  }
}
