import 'package:flutter/foundation.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/cache_config.dart';

import '../models/user.dart';

/// Resultaat van een login-achtige call (`/auth/login`, `/auth/switch`,
/// `POST /auth/households`, `/auth/invitations/accept` — allemaal dezelfde
/// vorm: tokens + user + households[]).
class LoginResult {
  const LoginResult({required this.user, required this.households});

  final User user;
  final List<Household> households;

  /// Het huishouden van de token (API: `isCurrent`) — `null` bij een
  /// setup-sessie (geen of meerdere huishoudens; API.md §2.1 v0.1.3).
  Household? get currentHousehold {
    for (final h in households) {
      if (h.isCurrent) return h;
    }
    return null;
  }

  /// Setup-fase: app vraagt een huishouden aanmaken/accepteren (0) of
  /// kiezen uit meerdere (2+).
  bool get isSetup => currentHousehold == null;
}

/// Sessietoestand die de UI observeert ([ChangeNotifier]).
class SessionState extends ChangeNotifier {
  SessionState({this.result});

  LoginResult? result;

  bool get isLoggedIn => result != null;

  /// `null` = nog geen huishouden gekozen (setup-fase of 0 huishoudens).
  Household? get currentHousehold => result?.currentHousehold;

  void apply(LoginResult newResult) {
    final previousHousehold = result?.currentHousehold?.id;
    final nextHousehold = newResult.currentHousehold?.id;
    result = newResult;
    notifyListeners();
    if (previousHousehold != nextHousehold) {
      // Huishouden gewisseld (of een sessie verschaft i.p.v. none): de
      // lokale product-/receptcaches behoren tot het oude huishouden →
      // leeg, zodat "mijn producten/recepten" van het nieuwe huishouden
      // live gehaald worden (géén data-overloop tussen huishoudens).
      CacheConfig.clearCaches();
    }
  }

  void clear() {
    result = null;
    notifyListeners();
    // Sessie-eind (logout, account-verwijdering, sessie verloren,
    // restore-fout): geen enkele cache mag overleven — de volgende user
    // of huishouden begint met een lege cache.
    CacheConfig.clearCaches();
  }
}

/// Auth-service uit `docs/API.md` §3: register, login, logout,
/// huishoudenslijst, huishouden aanmaken, huishouden wisselen en
/// uitnodigingen accepteren. Alle calls via [ApiClient] (één centrale
/// URL + token-verantwoordelijkheid).
class AuthService {
  AuthService(this._api, {SessionState? session})
      : session = session ?? SessionState();

  final ApiClient _api;

  /// De onderliggende API-laag (tokens, URL, foutformat) — zodat
  /// feature-services (bv. de allergen-masterlist) dezelfde
  /// centrale [ApiClient] gebruiken i.p.v. een eigen instantie.
  ApiClient get api => _api;

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final SessionState session;

  // ── Publiek (API.md §3: geen token nodig) ────────────────────────────

  /// `POST /auth/register` + direct inloggen. `409 CONFLICT` bij dubbele e-mail.
  Future<LoginResult> register(String email, String password) async {
    await _api.call('POST', '/auth/register',
        body: {'email': email, 'password': password});
    return login(email, password);
  }

  /// `POST /auth/login` (API.md §3, v0.1.3): exact 1 huishouden → direct
  /// een huishoudensgebonden sessie; 0 of 2+ → setup-sessie.
  Future<LoginResult> login(String email, String password) async {
    final json = await _api
        .call('POST', '/auth/login', body: {'email': email, 'password': password})
        as Map<String, dynamic>;
    final result = _resultFrom(json);
    session.apply(result);
    return result;
  }

  /// `POST /auth/invitations/accept` (API.md §3, v0.1.17) — geauthenticeerd:
  /// de aanroeper (via de gateway-header `X-User-Id`) wordt als MEMBER aan
  /// het uitgenodigde huishouden toegevoegd. De server maakt **nooit** een
  /// account aan: de app is vóór acceptatie ingelogd (deep link: eerst
  /// inloggen, daarna de link volgen).
  ///
  /// Machtiging — exact één van:
  /// - [token] — de uitnodigingstoken uit de link/QR (deep-linkpad,
  ///   [InvitePage]);
  /// - [code] + [email] samen — de 6-cijferige code uit de uitnodigings-e-mail
  ///   + het e-mailadres waar de uitnodiging naar is gestuurd (Settings →
  ///   "Ik heb een uitnodiging"; de server accepteert de code alleen als ze
  ///   tot dit adres hoort, anders dezelfde `404`).
  ///
  /// Retour: login-payload (tokens voor het uitgenodigde huishouden) —
  /// de sessie wordt aangevuld, het uitgenodigde huishouden is actief.
  /// Fouten: `400` onjuiste vorm · `404` onbekende token/code of code die
  /// niet tot dit adres hoort · `410` verlopen · `409` al gebruikt of al
  /// lid (allemaal als [ApiException] met de Nederlandse melding).
  Future<LoginResult> acceptInvitation({
    String? token,
    String? code,
    String? email,
  }) async {
    final body = <String, dynamic>{};
    if (token != null) {
      body['token'] = token;
    } else {
      if (code != null) body['code'] = code;
      if (email != null) body['email'] = email;
    }
    final json = await _api
        .call('POST', '/auth/invitations/accept', body: body)
        as Map<String, dynamic>;
    final result = _resultFrom(json);
    session.apply(result);
    return result;
  }

  // ── Wachtwoord vergeten (API.md §3, v0.1.4 — publiek) ─────────────────

  /// `POST /auth/password-reset/request` — altijd hetzelfde antwoord
  /// (anti-lek: de server onthult nooit of het adres bestaat). Alleen bij
  /// een bekend adres wordt er een e-mail met een reset-link gestuurd.
  Future<void> requestPasswordReset(String email) async {
    await _api.call('POST', '/auth/password-reset/request',
        body: {'email': email});
  }

  /// `POST /auth/password-reset/confirm` — de token (deep-link/QR link-token
  /// óf de gemitte code-token, API.md v0.1.8) bevestigt het nieuwe
  /// wachtwoord (`204`). Fouten: `404` onbekend · `410` verlopen · `409`
  /// al gebruikt (allemaal als [ApiException] met de Nederlandse melding).
  /// De app toont daarna het loginscherm.
  Future<void> confirmPasswordReset(String token, String newPassword) async {
    await _api.call('POST', '/auth/password-reset/confirm',
        body: {'token': token, 'newPassword': newPassword});
  }

  /// `GET /auth/password-reset/{token}/status` (API.md §3, v0.1.5) —
  /// read-only check of de reset-link (`204` = geldig; de link wordt níet
  /// opgebruikt). Fouten: `404` onbekend · `410` verlopen · `409` al
  /// gebruikt (zelfde Nederlandse melding als [confirmPasswordReset]). De
  /// app valideert ermee de link **vóór**dat de gebruiker een nieuw
  /// wachtwoord intypt.
  Future<void> checkPasswordResetStatus(String token) async {
    await _api.call('GET', '/auth/password-reset/$token/status');
  }

  /// `POST /auth/password-reset/verify-code` (API.md §3, v0.1.8) —
  /// de 6-cijferige code **én** het e-mailadres samen vormen de machtiging:
  /// de server accepteert de code alleen als ze tot dit adres hoort (een code
  /// van een ander adres faalt met dezelfde `404`). Op succes `200` met de
  /// gemitte `token` die de app voor [confirmPasswordReset] gebruikt —
  /// exact hetzelfde pad als de link/QR. Fouten: `400` onjuiste vorm ·
  /// `404` onbekende code of code die niet tot dit adres hoort ·
  /// `410` verlopen · `409` al gebruikt (Nederlandse melding).
  Future<String> verifyPasswordResetCode(String email, String code) async {
    final json = await _api.call(
            'POST', '/auth/password-reset/verify-code',
            body: {'email': email, 'code': code}) as Map<String, dynamic>;
    return json['token'] as String;
  }

  // ── E-mailadres wijzigen via verificatie (API.md §3, v0.1.13) ─────────

  /// `POST /auth/me/email-change` (auth'd) — de aanvraag. De server checkt
  /// of het nieuwe adres al in gebruik is (`409 CONFLICT`, direct zichtbaar
  /// in de app) en stuurt anders een verificatie-e-mail met link +
  /// 6-cijferige code naar het **nieuwe** adres. Retourneert de
  /// `message` die de app toont ("verificatie-e-mail is gestuurd naar …").
  Future<String> requestEmailChange(String newEmail) async {
    final json = await _api.call('POST', '/auth/me/email-change',
            body: {'newEmail': newEmail}) as Map<String, dynamic>;
    return json['message'] as String;
  }

  /// `POST /auth/email-change/verify-code` (publiek, v0.1.13) —
  /// de 6-cijferige code **én** het nieuwe e-mailadres samen vormen de
  /// check (zelfde binding-patroon als de reset-flow v0.1.8): de server
  /// accepteert de code alleen als ze tot dit adres hoort (ander adres →
  /// dezelfde `404`). Op succes `200` met de gemitte `token` die de app
  /// voor [confirmEmailChange] gebruikt — hetzelfde pad als de deep link.
  Future<String> verifyEmailChangeCode(String newEmail, String code) async {
    final json = await _api.call(
            'POST', '/auth/email-change/verify-code',
            body: {'newEmail': newEmail, 'code': code}) as Map<String, dynamic>;
    return json['token'] as String;
  }

  /// `POST /auth/email-change/confirm` (publiek, v0.1.13) — de token
  /// (deep-link `…/verify-email/{token}` óf de gemitte code-token)
  /// bevestigt de wijziging (`204`). Fouten: `404` onbekend · `410`
  /// verlopen · `409` al gebruikt of adres intussen ingepakt (allemaal
  /// [ApiException] met de Nederlandse melding).
  ///
  /// **Sessie:** de server trekt na bevestiging <b>alle</b>
  /// refresh-sessies in (de e-mail is de login-identiteit — op elk
  /// apparaat opnieuw inloggen). De app haalt daarna de nieuwe user op
  /// (het access token is nog geldig) en werkt [session] bij; zodra het
  /// access token verloopt vraagt de gateway een refresh aan en logt de
  /// user uit met de nieuwe e-mail.
  Future<User> confirmEmailChange(String token) async {
    await _api.call('POST', '/auth/email-change/confirm',
        body: {'token': token});
    final updated = await me();
    final current = session.result;
    if (current != null) {
      session.apply(LoginResult(user: updated, households: current.households));
    }
    return updated;
  }

  /// `GET /auth/email-change/{token}/status` (publiek, v0.1.13) —
  /// read-only check van de verificatielink (`204` = geldig; de link
  /// wordt níet opgebruikt). Fouten: `404` onbekend · `410` verlopen ·
  /// `409` al gebruikt (zelfde Nederlandse melding als
  /// [confirmEmailChange]). De app valideert ermee de link **vóór**dat
  /// de gebruiker bevestigt (zelfde aanpak als de reset-status, v0.1.5).
  Future<void> checkEmailChangeStatus(String token) async {
    await _api.call('GET', '/auth/email-change/$token/status');
  }

  // ── Authenticated (tokens via ApiClient) ─────────────────────────────

  /// `GET /auth/me` — profiel van de actieve user.
  Future<User> me() async {
    final json = await _api.call('GET', '/auth/me') as Map<String, dynamic>;
    return User.fromJson(json);
  }

  /// `PATCH /auth/me` (API.md §3): **alleen de meegegeven** velden worden
  /// gewijzigd — ongegeven velden blijven onaangetast. Retourneert de
  /// bijgewerkte user én update de [session] (het app-scherm herbouwt via
  /// de ChangeNotifier).
  ///
  /// **E-mail wijzigen zit hier níét meer in** (API.md v0.1.13): die
  /// loopt uitsluitend door de verificatie-flow ([requestEmailChange] →
  /// code/link in de e-mail → [confirmEmailChange]).
  ///
  /// - [name]: `''` (leeg) = naam wissen (API: `name.isBlank() → null`).
  /// - [avatarRef]: `files/…`-ref (API.md §7, uit [FileService.uploadAvatar]);
  ///   `''` (leeg) = avatar wissen; `null` = ongewijzigd (zelfde
  ///   tri-state-conventie als [name]).
  /// - [allergens]: `null` = ongewijzigd; `[]` = alle allergenen wissen.
  ///   Lijst met **masterlist-ids** (API v0.1.14; `GET /recipes/allergens`).
  /// - [avoidProducts]: `null` = ongewijzigd; `[]` = alle te-avoid-producten
  ///   wissen. Lijst met **product-ids** uit de catalogus (API v0.1.16;
  ///   `GET /recipes/products`) — in de praktijk alleen globale ids (het
  ///   profiel kent geen huishouden).
  /// - [birthDate]: ISO `YYYY-MM-DD`; `null` = ongewijzigd, `''` = wissen
  ///   (zelfde tri-state-conventie als [name]).
  Future<User> patchMe({
    String? name,
    String? avatarRef,
    List<String>? allergens,
    List<String>? avoidProducts,
    String? birthDate,
  }) async {
    // Null-aware elements: `null`-waarden worden uit de body gelaten
    // ("alleen opgegeven velden worden gewijzigd", API.md §3).
    final body = <String, dynamic>{
      'name': ?name,
      'avatarRef': ?avatarRef,
      if (allergens != null)
        'allergens': List<String>.of(allergens),
      if (avoidProducts != null)
        'avoidProducts': List<String>.of(avoidProducts),
      'birthDate': ?birthDate,
    };
    final json =
        await _api.call('PATCH', '/auth/me', body: body) as Map<String, dynamic>;
    final updated = User.fromJson(json);
    final current = session.result;
    if (current != null) {
      session.apply(LoginResult(user: updated, households: current.households));
    }
    return updated;
  }

  /// `POST /auth/me/password` (API.md §3): wachtwoord wijzigen.
  /// `204` bij succes; `401 UNAUTHENTICATED` bij onjuist oud wachtwoord.
  Future<void> changePassword(String oldPassword, String newPassword) async {
    await _api.call('POST', '/auth/me/password',
        body: {'oldPassword': oldPassword, 'newPassword': newPassword});
  }

  /// Sessie herstellen bij appstart: als er een token-pair opgeslagen is,
  /// haal dan de user + huishoudens op (API.md §3) en vul [session].
  /// De UI (MyApp) herbouwt via SessionState en toont het juiste scherm.
  ///
  /// - geen tokens opgeslagen → geen actie (app blijft op login);
  /// - 401 (sessie intrekken/verlopen) → tokens zijn al gewist, sessie leeg;
  /// - netwerkfout → tokens **blijven** bewaard (mogelijk tijdelijk).
  Future<void> restoreSession() async {
    final pair = await _api.tokens;
    if (!pair.hasTokens) return;

    try {
      final user = await me();
      final myHouseholds = await households();
      session.apply(LoginResult(user: user, households: myHouseholds));
    } on ApiException {
      session.clear();
    } catch (_) {
      // Netwerk: sessie staat nog niet vast, tokens blijven opgeslagen.
    }
  }

  /// `GET /auth/households` — alle huishoudens van de user (kan leeg zijn).
  Future<List<Household>> households() async {
    final list = await _api.call('GET', '/auth/households') as List<dynamic>?;
    return (list ?? const []).whereType<Map<String, dynamic>>().map(Household.fromJson).toList();
  }

  /// `POST /auth/households` (API.md §3 v0.1.3): nieuw huishouden; retour =
  /// login-payload met tokens voor het nieuwe huishouden (aanmaker = OWNER).
  Future<LoginResult> createHousehold(String name) async {
    final json = await _api
        .call('POST', '/auth/households', body: {'name': name})
        as Map<String, dynamic>;
    final result = _resultFrom(json);
    session.apply(result);
    return result;
  }

  /// `POST /auth/switch` — huishouden wisselen (nieuwe token-pair).
  Future<LoginResult> switchHousehold(String householdId) async {
    final json = await _api
        .call('POST', '/auth/switch', body: {'householdId': householdId})
        as Map<String, dynamic>;
    final result = _resultFrom(json);
    session.apply(result);
    return result;
  }

  /// `POST /auth/logout` — invalideert de refresh-sessie van het actieve
  /// huishouden (of de setup-sessie). Wist daarna de lokale tokens.
  Future<void> logout() async {
    await _api.call('POST', '/auth/logout');
    await _api.clearTokens();
    session.clear();
  }

  /// `DELETE /auth/account` (API.md §3, v0.1.20) — eigen account (en alle
  /// huishoudens waarvan de user het enige lid is) definitief verwijderen.
  /// Alle deelnames beëindigen, **alle** refresh-sessies van de user
  /// intrekken (overal uitloggen). Retour `204`; daarna lokale tokens
  /// wissen en de sessie legen → de app herbouwt naar het loginscherm.
  ///
  /// Eigenaars van huishoudens met andere leden krijgen een
  /// [ApiException] met status 409 (eerst eigenaarschap overdragen).
  Future<void> deleteAccount() async {
    await _api.call('DELETE', '/auth/account');
    await _api.clearTokens();
    session.clear();
  }

  // ── Helpers ──────────────────────────────────────────────────────────

  LoginResult _resultFrom(Map<String, dynamic> json) {
    return LoginResult(
      user: User.fromJson(json['user'] as Map<String, dynamic>),
      households: (json['households'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Household.fromJson)
          .toList(),
    );
  }
}

/// Fout-melding helper: toont de Nederlandse API-fout (API.md §1.1) —
/// bij ontbreken een valback per situatie.
String? errorMessage(Object e, {String fallback = 'Iets ging mis. Probeer het opnieuw.'}) {
  if (e is ApiException) return e.message;
  if (e is NetworkException) return e.message;
  return fallback;
}
