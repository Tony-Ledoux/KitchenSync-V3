// Gebruikers- en huishoudensmodellen — 1-op-1 met `docs/API.md` §3 (`/auth`),
// zodat de API-responses direct kunnen worden geparst.

/// Rol binnen een huishouden (API: `OWNER` | `MEMBER`).
enum HouseholdRole { owner, member }

extension HouseholdRoleX on HouseholdRole {
  String get label => switch (this) {
        HouseholdRole.owner => 'Eigenaar',
        HouseholdRole.member => 'Lid',
      };

  static HouseholdRole parse(String? value) => switch (value?.toUpperCase()) {
        'OWNER' => HouseholdRole.owner,
        _ => HouseholdRole.member,
      };
}

/// Allergenen van een gebruiker (API v0.1.14: `allergens: [allergenId]`) —
/// een lijst met **masterlist-ids** uit de recipe-service
/// (`GET /recipes/allergens`, EU-14). De toonbare naam haalt de UI uit de
/// masterlist; "eigen allergieën" (vrije tekst) bestaan niet meer.

/// Een accounthouder (API: `user` uit login/register, `GET /auth/me`).
class User {
  const User({
    required this.id,
    required this.email,
    this.name,
    this.avatarRef,
    this.allergens = const <String>[],
    this.avoidProducts = const <String>[],
    this.birthDate,
  });

  final String id;
  final String email;
  final String? name;
  final String? avatarRef;
  final List<String> allergens;

  /// Te vermijden producten (API.md §3, v0.1.16): product-ids uit de
  /// productcatalogus (recipe-service, `GET /recipes/products`). Het
  /// profiel is huishoudens-onafhankelijk → in de praktijk alleen
  /// **globale** product-ids; de toonbare naam haalt de UI uit de catalogus.
  final List<String> avoidProducts;

  /// Optionele geboortedatum, ISO `YYYY-MM-DD` (API.md §3); `null` = niet
  /// opgegeven.
  final String? birthDate;

  /// Initialen voor de avatar-vallback (max 2 letters, uit naam of e-mail).
  String get initials {
    final source = (name ?? email).trim();
    if (source.isEmpty) return '?';
    final parts = source.split(RegExp(r'[\s._-]+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return (parts.first[0] + parts.last[0]).toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : source.length).toUpperCase();
  }

  String get displayName => (name ?? email).trim();

  User copyWith({
    String? email,
    String? name,
    String? avatarRef,
    List<String>? allergens,
    List<String>? avoidProducts,
    String? birthDate,
  }) {
    return User(
      id: id,
      email: email ?? this.email,
      name: name ?? this.name,
      avatarRef: avatarRef ?? this.avatarRef,
      allergens: allergens ?? this.allergens,
      avoidProducts: avoidProducts ?? this.avoidProducts,
      birthDate: birthDate ?? this.birthDate,
    );
  }

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        email: json['email'] as String,
        name: json['name'] as String?,
        avatarRef: json['avatarRef'] as String?,
        allergens: (json['allergens'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        avoidProducts: (json['avoidProducts'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        birthDate: json['birthDate'] as String?,
      );
}

/// Een huishouden waar de user lid van is (API: `households[]`,
/// `GET /auth/households`). `isCurrent` = het huishouden van de token.
class Household {
  const Household({
    required this.id,
    required this.name,
    required this.role,
    this.isCurrent = false,
  });

  final String id;
  final String name;
  final HouseholdRole role;
  final bool isCurrent;

  Household copyWith({String? name, HouseholdRole? role, bool? isCurrent}) {
    return Household(
      id: id,
      name: name ?? this.name,
      role: role ?? this.role,
      isCurrent: isCurrent ?? this.isCurrent,
    );
  }

  factory Household.fromJson(Map<String, dynamic> json) => Household(
        id: json['householdId'] as String,
        name: json['name'] as String,
        role: HouseholdRoleX.parse(json['role'] as String?),
        isCurrent: json['isCurrent'] as bool? ?? false,
      );
}
