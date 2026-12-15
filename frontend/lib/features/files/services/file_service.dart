import 'dart:typed_data';

import 'package:frontend/core/data/api_client.dart';

/// File-service uit `docs/API.md` §7 — mediaopslag op RustFS (S3) via de
/// gateway: upload (`POST /files`), ophalen (`GET /files/{path…}`) en
/// verwijderen (`DELETE /files/{path…}`).
///
/// Alle calls via [ApiClient] (één centrale URL + tokens). Tenant-context
/// komt uit de gateway-headers (API.md §2.3) — de app stuurt die niet zelf.
class FileService {
  FileService(this._api);

  final ApiClient _api;

  /// Maximaal bestandsgewicht (API.md §7: "JPG/PNG, max 8 MB"). De app
  /// valideert dit lokaal **vóór** verzending, zodat de gebruiker een
  /// directe foutmelding krijgt i.p.v. een `413` na het uploaden.
  static const int maxFileBytes = 8 * 1024 * 1024;

  /// Valideert een gekozen avatar vóór upload (API.md §7: JPG/PNG,
  /// max 8 MB) en retourneert de content-type voor de upload.
  ///
  /// [AvatarValidationException] bij overtreding — de melding is
  /// Nederlands en toonbaar zonder extra context.
  static String validateAvatarBytes(List<int> bytes) {
    if (bytes.isEmpty) {
      throw const AvatarValidationException(
          'Het bestand is leeg. Kies een andere afbeelding.');
    }
    if (bytes.length > maxFileBytes) {
      throw const AvatarValidationException(
          'De afbeelding is groter dan 8 MB. Kies een kleiner bestand.');
    }
    // Magic numbers: JPEG = FF D8 FF · PNG = 89 50 4E 47.
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    throw const AvatarValidationException(
        'Alleen JPG- of PNG-afbeeldingen zijn toegestaan.');
  }

  /// `POST /files` (API.md §7) — de kern-upload voor **alle** scopes
  /// (`avatars` | `products` | `recipes` | `catalog`) → de `files/…`-ref
  /// die de caller koopt (`avatarRef` via `PATCH /auth/me`, `photoRef` via
  /// `POST`/`PATCH /recipes/products`, …).
  ///
  /// [contentType] moet `image/jpeg` of `image/png` zijn (ander → `415`
  /// UNSUPPORTED_MEDIA_TYPE, API.md §7).
  Future<String> upload({
    required List<int> bytes,
    required String filename,
    required String contentType,
    required String scope,
  }) async {
    final json = await _api.upload(
      '/files',
      fileBytes: bytes,
      filename: filename,
      contentType: contentType,
      fields: {'scope': scope},
    ) as Map<String, dynamic>;
    return json['ref'] as String;
  }

  /// `POST /files` met `scope=avatars` (API.md §7) → de `files/…`-ref die
  /// de caller koopt via `PATCH /auth/me` (`avatarRef`).
  Future<String> uploadAvatar({
    required List<int> bytes,
    required String filename,
    required String contentType,
  }) =>
      upload(
        bytes: bytes,
        filename: filename,
        contentType: contentType,
        scope: 'avatars',
      );

  /// `POST /files` met `scope=products` (API.md §7) → de `files/…`-ref die
  /// `POST`/`PATCH /recipes/products` opslaat in `photoRef`.
  Future<String> uploadProductPhoto({
    required List<int> bytes,
    required String filename,
    required String contentType,
  }) =>
      upload(
        bytes: bytes,
        filename: filename,
        contentType: contentType,
        scope: 'products',
      );

  /// `GET /files/{path…}` — de beeldbytes van een `files/…`-ref
  /// (tenant-check door de service; mismatch → `404`).
  ///
  /// Via [ApiClient.getBytes] en **niet** `Image.network`: de afbeeldingen
  /// zijn tenant-gescopet en vereisen de `Authorization`-header, die
  /// `Image.network` niet kan sturen.
  Future<Uint8List> fileBytes(String ref) => _api.getBytes('/$ref');

  /// Avatar-byte-ophaling (zelfde call als [fileBytes], avatar-naam voor
  /// bestaande callers).
  Future<Uint8List> avatarBytes(String ref) => fileBytes(ref);

  /// `DELETE /files/{path…}` — het bestand zelf opruimen (na het
  /// wissen van de ref op het domein-object). Best effort: een mislukte
  /// verwijdering levert hooguit een verweesd bestand op, géén onjuiste
  /// domeinstatus.
  Future<void> deleteFile(String ref) => _api.call('DELETE', '/$ref');

  /// Avatar-bestand opruimen (zelfde call als [deleteFile]).
  Future<void> deleteAvatar(String ref) => deleteFile(ref);
}

/// Lokale validatiefout (grootte/type, API.md §7) — de Nederlandse
/// [message] is direct toonbaar in de app.
class AvatarValidationException implements Exception {
  const AvatarValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}
