// Lokale gebruikersmodellen (visuele staat — nog geen API-koppeling).
//
// Velden volgen de velden uit `docs/API.md` §3 (`/auth`), zodat we later
// de modellen 1-op-1 kunnen koppelen aan de API-responses.

/// Rol binnen een huishouden (API: `OWNER` | `MEMBER`).
enum HouseholdRole { owner, member }

extension HouseholdRoleX on HouseholdRole {
  String get label => switch (this) {
        HouseholdRole.owner => 'Eigenaar',
        HouseholdRole.member => 'Lid',
      };
}

/// Een accounthouder (API: user uit `GET /auth/me`).
class User {
  const User({
    required this.email,
    this.name,
    this.avatarRef,
    this.allergens = const <String>[],
  });

  final String email;
  final String? name;
  final String? avatarRef;
  final List<String> allergens;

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

  User copyWith({String? email, String? name, String? avatarRef, List<String>? allergens}) {
    return User(
      email: email ?? this.email,
      name: name ?? this.name,
      avatarRef: avatarRef ?? this.avatarRef,
      allergens: allergens ?? this.allergens,
    );
  }
}

/// Een huishouden waar de user lid van is (API: `GET /auth/households`).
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
}
