/// Openstaande uitnodiging (API.md §3: `GET /auth/households/{id}/invitations`).
///
/// 1-op-1 met `InvitationDto` uit de auth-service; de retour van
/// `POST /auth/households/{id}/invitations` (`InvitationResponse`) past
/// er ook in (`note`/`createdAt` dan `null`).
class Invitation {
  const Invitation({
    required this.invitationId,
    required this.email,
    this.note,
    this.createdAt,
    this.expiresAt,
  });

  final String invitationId;
  final String email;

  /// Optionele noot die mee in de uitnodigings-e-mail ging (API.md §3).
  final String? note;

  /// ISO-timestamps (API v0.1.1); `null` = niet bekend.
  final String? createdAt;
  final String? expiresAt;

  factory Invitation.fromJson(Map<String, dynamic> json) => Invitation(
        invitationId: json['invitationId'] as String,
        email: json['email'] as String,
        note: json['note'] as String?,
        createdAt: json['createdAt'] as String?,
        expiresAt: json['expiresAt'] as String?,
      );
}
