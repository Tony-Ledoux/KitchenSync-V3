// Deep-link parsing voor de e-mailverificatielink (API.md §3, v0.1.13):
// `…/verify-email/{token}` → token; open/clear gedrag van de
// [ChangeNotifier] die [MyApp] observeert.
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/features/auth/data/email_change_link.dart';

void main() {
  group('EmailChangeLink.tokenFromUri', () {
    test('pakt de token uit /verify-email/{token} (host-agnostisch)', () {
      final uri = Uri.parse('https://app.kitchensync.be/verify-email/abc-123');
      expect(EmailChangeLink.tokenFromUri(uri), 'abc-123');
    });

    test('werkt ook met query-param-fallback (?token=…)', () {
      final uri = Uri.parse('https://app.kitchensync.be/verify-email?token=xyz-456');
      expect(EmailChangeLink.tokenFromUri(uri), 'xyz-456');
    });

    test('negeert een andere route (bv. reset-password)', () {
      final uri = Uri.parse('https://app.kitchensync.be/reset-password/abc-123');
      expect(EmailChangeLink.tokenFromUri(uri), isNull);
    });

    test('negeert /verify-email zonder token-segment', () {
      final uri = Uri.parse('https://app.kitchensync.be/verify-email');
      expect(EmailChangeLink.tokenFromUri(uri), isNull);
    });

    test('null URI → null', () {
      expect(EmailChangeLink.tokenFromUri(null), isNull);
    });
  });

  group('open/clear (ChangeNotifier voor MyApp)', () {
    test('open → token zichtbaar + notify; clear → leeg + notify', () {
      final link = EmailChangeLink();
      var notified = 0;
      link.addListener(() => notified++);

      link.open('token-1');
      expect(link.token, 'token-1');
      expect(notified, 1);

      link.clear();
      expect(link.token, isNull);
      expect(notified, 2);

      // Dubbel clear: geen extra notify (idempotent).
      link.clear();
      expect(notified, 2);
    });

    test('leeg/whitespace-token → null (geen valse deep link)', () {
      final link = EmailChangeLink();
      link.open('   ');
      expect(link.token, isNull);
    });
  });
}
