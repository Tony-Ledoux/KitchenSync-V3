// Opslaglocatie — 1-op-1 met `docs/API.md` §6 (stock-service):
// een huishouden heeft **meerdere** opslaglocaties (ijskast, vriezer,
// kast, …) waaraan de voorraad gekoppeld is.
import 'package:flutter/material.dart';

/// Locatietype (API: `IJSKAST | DIEPVRIEZER | KAST | ANDER`).
enum StorageLocationType {
  ijskast('IJSKAST', 'IJskast'),
  diepvriezer('DIEPVRIEZER', 'Diepvriezer'),
  kast('KAST', 'Kast'),
  ander('ANDER', 'Ander');

  const StorageLocationType(this.apiValue, this.label);

  /// API-enumwaarde (hoofdletters, exact zoals API.md §6).
  final String apiValue;

  /// Menselijke toonaanduiding.
  final String label;

  /// Icoon per type.
  IconData get icon => switch (this) {
        ijskast => Icons.kitchen_outlined,
        diepvriezer => Icons.ac_unit_outlined,
        kast => Icons.inventory_2_outlined,
        ander => Icons.folder_outlined,
      };

  /// API-waarde → enum; onbekend = `ANDER` (zoals de UI het toont).
  static StorageLocationType parse(String? value) =>
      switch (value?.toUpperCase()) {
        'IJSKAST' => ijskast,
        'DIEPVRIEZER' => diepvriezer,
        'KAST' => kast,
        _ => ander,
      };
}

/// Een opslaglocatie van een huishouden (API: `StorageLocation`, §6).
class StorageLocation {
  const StorageLocation({
    required this.id,
    required this.householdId,
    required this.type,
    required this.name,
    required this.physicalLocation,
  });

  final String id;

  /// Eigenaar-huishouden; de call zelf stuurt dit **nooit** mee
  /// (tenant-context komt uit de gateway-headers — AGENTS.md), de
  /// response echoet het terug.
  final String householdId;

  /// Het soort toestel (ijskast, vriezer, kast, …) — een label.
  final StorageLocationType type;

  /// Naam van het toestel ("koelkast", "vriezer", …).
  final String name;

  /// Fysieke ruimte ("keuken", "gang", …). Samen met [name] vormt dit de
  /// unieke identiteit in het huishouden (API v0.1.19): dezelfde naam mag
  /// wél in een andere ruimte, maar in dezelfde ruimte niet (server: `409`).
  final String physicalLocation;

  factory StorageLocation.fromJson(Map<String, dynamic> json) =>
      StorageLocation(
        id: json['id'] as String,
        householdId: json['householdId'] as String? ?? '',
        type: StorageLocationType.parse(json['type'] as String?),
        name: json['name'] as String? ?? '',
        physicalLocation: json['physicalLocation'] as String? ?? '',
      );
}
