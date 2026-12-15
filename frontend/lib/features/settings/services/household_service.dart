import 'package:frontend/core/data/api_client.dart';

import '../models/child_profile.dart';
import '../models/invitation.dart';
import '../models/member.dart';

/// Huishoudensspecifieke endpoints van het actieve huishouden
/// (API.md §3 "Huishouden & lidmaatschap" + "Kindprofielen", v0.1.1):
/// leden, uitnodigingen en kindprofielen onder
/// `/auth/households/{id}/…`. Alle calls via de centrale [ApiClient]
/// (AGENTS.md: "API-calls alleen via serviceklassen").
///
/// De tenant-context komt uit de gateway-headers (`X-User-Id` etc.,
/// API.md §2.3) — de UI stuurt **nooit** een `householdId` in de body;
/// die staat alleen in de URL en die is het actieve huishouden.
class HouseholdService {
  HouseholdService(this._api);

  final ApiClient _api;

  // ── Leden (API.md §3) ─────────────────────────────────────────────────

  /// `GET /auth/households/{id}/members` — de leden (OWNER eerst).
  /// De response bevat óók `children`; die haalt [children] apart op
  /// (dediceerder + dezelfde lijst als `GET …/children`).
  Future<List<Member>> members(String householdId) async {
    final json = await _api.call(
            'GET', '/auth/households/$householdId/members') as Map<String, dynamic>;
    final list = json['members'] as List<dynamic>? ?? const <dynamic>[];
    return list.whereType<Map<String, dynamic>>().map(Member.fromJson).toList();
  }

  /// `DELETE /auth/households/{id}/members/{userId}` (API.md §3):
  /// OWNER verwijdert een ander; **elk lid mag zichzelf** verwijderen
  /// (uitloggen uit dit huishouden). De eigenaar kan níét verwijderd
  /// worden (`409 CONFLICT` — eerst owner-transfer).
  Future<void> removeMember(String householdId, String memberUserId) async {
    await _api.call(
        'DELETE', '/auth/households/$householdId/members/$memberUserId');
  }

  /// `POST /auth/households/{id}/transfer-owner` (API.md §3, OWNER):
  /// atomaire owner-overdracht naar [memberUserId] (doel moet MEMBER zijn,
  /// anders `409 CONFLICT`); de roeper zelf wordt dan MEMBER.
  Future<void> transferOwner(String householdId, String toUserId) async {
    await _api
        .call('POST', '/auth/households/$householdId/transfer-owner', body: {
      'toUserId': toUserId,
    });
  }

  // ── Uitnodigingen (API.md §3) ────────────────────────────────────────

  /// `POST /auth/households/{id}/invitations` (OWNER or MEMBER):
  /// `{email, note?}` → uitnodiging (token, TTL 72 h) + e-mail via de
  /// mail-service. Retour = `InvitationResponse`
  /// (`{invitationId, email, expiresAt}`), gemappt naar [Invitation].
  /// Fouten: `400` onjuiste e-mail · `409` adres is al lid.
  Future<Invitation> inviteMember(
    String householdId,
    String email, {
    String? note,
  }) async {
    final json = await _api.call('POST', '/auth/households/$householdId/invitations',
        body: {'email': email, 'note': ?note}) as Map<String, dynamic>;
    return Invitation.fromJson(json);
  }

  /// `GET /auth/households/{id}/invitations` — openstaande uitnodigingen.
  Future<List<Invitation>> pendingInvitations(String householdId) async {
    final list = await _api.call(
        'GET', '/auth/households/$householdId/invitations') as List<dynamic>?;
    return (list ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(Invitation.fromJson)
        .toList();
  }

  /// `DELETE /auth/households/{id}/invitations/{invitationId}` —
  /// openstaande uitnodiging intrekken (`409` als al geaccepteerd).
  Future<void> revokeInvitation(
      String householdId, String invitationId) async {
    await _api.call(
        'DELETE', '/auth/households/$householdId/invitations/$invitationId');
  }

  // ── Kindprofielen (API.md §3, v0.1.1) ───────────────────────────────

  /// `GET /auth/households/{id}/children` — de kindprofielen (oude→nieuw).
  Future<List<ChildProfile>> children(String householdId) async {
    final list = await _api.call(
        'GET', '/auth/households/$householdId/children') as List<dynamic>?;
    return (list ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(ChildProfile.fromJson)
        .toList();
  }

  /// `POST /auth/households/{id}/children`:
  /// `{name, birthDate?, allergens[], avoidProducts[]?}`.
  /// [name] verplicht (`400` als leeg); [birthDate] = ISO `YYYY-MM-DD`;
  /// [allergens] = masterlist-ids (`null`/`[]` = geen allergenen);
  /// [avoidProducts] = product-ids uit de catalogus
  /// (`null`/`[]` = géén te-venijden-producten; v0.1.22).
  /// Retour = het aangemaakte kindprofiel.
  Future<ChildProfile> createChild(
    String householdId, {
    required String name,
    String? birthDate,
    List<String>? allergens,
    List<String>? avoidProducts,
  }) async {
    final json = await _api.call('POST', '/auth/households/$householdId/children',
        body: {
          'name': name,
          'birthDate': birthDate,
          'allergens': allergens ?? const <String>[],
          'avoidProducts': avoidProducts ?? const <String>[],
        }) as Map<String, dynamic>;
    return ChildProfile.fromJson(json);
  }

  /// `PATCH /auth/households/{id}/children/{childId}` — **alleen
  /// meegestuurde velden** worden bijgewerkt (contract API.md §3;
  /// `null`-velden worden niet verstuurd). [allergens]/[avoidProducts]
  /// tri-state: `null` = ongewijzigd, `[]` = wissen (v0.1.22);
  /// [birthDate] kan niet gewist worden (server: `null` = ongewijzigd).
  Future<ChildProfile> updateChild(
    String householdId,
    String childId, {
    String? name,
    String? birthDate,
    List<String>? allergens,
    List<String>? avoidProducts,
  }) async {
    final json = await _api.call('PATCH', '/auth/households/$householdId/children/$childId',
        body: {
          'name': ?name,
          'birthDate': ?birthDate,
          'allergens': ?allergens,
          'avoidProducts': ?avoidProducts,
        }) as Map<String, dynamic>;
    return ChildProfile.fromJson(json);
  }

  /// `DELETE /auth/households/{id}/children/{childId}` —
  /// `404` als het profiel niet (meer) bij dit huishouden hoort.
  Future<void> deleteChild(String householdId, String childId) async {
    await _api.call('DELETE', '/auth/households/$householdId/children/$childId');
  }

  // ── Huishouden zelf (API.md §3) ──────────────────────────────────────

  /// `DELETE /auth/households/{id}` (OWNER, API.md §3): het huishouden
  /// én al zijn data worden cascade-verwijderd (de overige services
  /// worden server-intern opgeroepen) — onomkeerbaar. `204` bij succes;
  /// `404` buiten je tenant · `403` niet-OWNER · `409` bij cascade-fout.
  ///
  /// **Sessie:** de server trekt de refresh-sessie van dit huishouden
  /// in. De UI kiest daarna het eerstvolgende huishouden uit de lijst
  /// (via `POST /auth/switch`) of valt terug op de setup-sessie
  /// (geen actief huishouden) — zie settings-page.
  Future<void> deleteHousehold(String householdId) async {
    await _api.call('DELETE', '/auth/households/$householdId');
  }
}
