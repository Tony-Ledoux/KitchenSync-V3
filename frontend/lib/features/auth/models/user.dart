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

/// Allergene van een gebruiker (API: `{allergenId?, customText?}` —
/// `allergenId` verwijst naar de recipe-service masterlist, `customText`
/// naar een eigen term; minstens één veld is gevuld).
class Allergen {
  const Allergen({this.allergenId, this.customText});

  final String? allergenId;
  final String? customText;

  /// Toonbare naam (eigen term voorkeur, anders de masterlist-id).
  String get label => (customText ?? allergenId ?? '').trim();

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{
      if (allergenId != null) 'allergenId': allergenId,
      if (customText != null) 'customText': customText,
    };
    return json;
  }

  factory Allergen.fromJson(Map<String, dynamic> json) => Allergen(
        allergenId: json['allergenId'] as String?,
        customText: json['customText'] as String?,
      );
}

/// Een accounthouder (API: `user` uit login/register, `GET /auth/me`).
class User {
  const User({
    required this.id,
    required this.email,
    this.name,
    this.avatarRef,
    this.allergens = const <Allergen>[],
    this.birthDate,
  });

  final String id;
  final String email;
  final String? name;
  final String? avatarRef;
  final List<Allergen> allergens;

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
    List<Allergen>? allergens,
    String? birthDate,
  }) {
    return User(
      id: id,
      email: email ?? this.email,
      name: name ?? this.name,
      avatarRef: avatarRef ?? this.avatarRef,
      allergens: allergens ?? this.allergens,
      birthDate: birthDate ?? this.birthDate,
    );
  }

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        email: json['email'] as String,
        name: json['name'] as String?,
        avatarRef: json['avatarRef'] as String?,
        allergens: (json['allergens'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(Allergen.fromJson)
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
