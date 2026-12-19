import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_text_field.dart';

/// Dialog om de gateway-URL te wijzigen: veld met [Form]-validator,
/// "Opslaan" (schrijft naar [ApiConfig] + [SharedPreferencesAsync]).
class UrlDialog extends StatefulWidget {
  const UrlDialog({super.key, required this.initial});

  final String initial;

  @override
  State<UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<UrlDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
            if (!_formKey.currentState!.validate()) return;
            ApiConfig.setBaseUrl(_controller.text);
            Navigator.of(context).pop(true);
          },
          child: const Text('Opslaan'),
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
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
              validator: Validators.url(),
            ),
          ],
        ),
      ),
    );
  }
}
