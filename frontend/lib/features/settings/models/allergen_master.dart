/// Eén entry uit de allergen-masterlist (API.md §4, recipe-service).
///
/// [id] = stabiele leesbare slug (bv. `gluten`) — dit is de waarde die de
/// app opslaat als `allergenId` in het gebruikersprofiel (API.md §3).
/// [examples] = voorbeelden die de app als **subtitle** onder de naam toont
/// in de allergen-kieslijst.
class AllergenMaster {
  const AllergenMaster({
    required this.id,
    required this.name,
    this.examples = const <String>[],
  });

  final String id;
  final String name;
  final List<String> examples;

  /// Subtitled tekst: de voorbeelden, komma-gescheiden ("" als leeg).
  String get tooltip => examples.join(', ');

  factory AllergenMaster.fromJson(Map<String, dynamic> json) => AllergenMaster(
        id: json['id'] as String,
        name: json['name'] as String,
        examples: (json['examples'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
      );
}
