/// Huishoudens-rating op een recept (API.md §4, v0.1.31).
///
/// [profileId] = vóór wie de rating geldt (user-id óf kindprofiel-id);
/// [ratedByUserId] = wie hem zette (ook anders bij "namens kind" — de
/// ouder die vóór het kind rateert). Eén rating per huishouden + recept +
/// profiel (upsert, server-side). De app mapt de ids naar namen via de
/// sessie- en kindprofielen — de recipe-service lost ze bewust níét op.
class RecipeRating {
  const RecipeRating({
    required this.id,
    required this.profileId,
    required this.ratedByUserId,
    required this.value,
    this.comment,
    this.updatedAt,
  });

  final String id;
  final String profileId;
  final String ratedByUserId;

  /// 1..5 sterren.
  final int value;

  /// Optionele toelichting bij de rating.
  final String? comment;

  /// ISO-timestamp van de laatste wijziging (upsert).
  final String? updatedAt;

  factory RecipeRating.fromJson(Map<String, dynamic> json) => RecipeRating(
        id: json['id'] as String? ?? '',
        profileId: json['profileId'] as String? ?? '',
        ratedByUserId: json['ratedByUserId'] as String? ?? '',
        value: (json['value'] as num?)?.toInt() ?? 0,
        comment: json['comment'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'ratedByUserId': ratedByUserId,
        'value': value,
        'comment': comment,
        'updatedAt': updatedAt,
      };
}

/// Gemiddelde + aantal ratings van dit recept in het huishouden
/// (API.md §4, v0.1.31): [average] afgerond op 1 decimaal (0 = nog
/// niemand heeft gerateerd), [count] = aantal ratingen.
class RatingAverage {
  const RatingAverage({required this.average, required this.count});

  final double average;
  final int count;

  factory RatingAverage.fromJson(Map<String, dynamic> json) => RatingAverage(
        average: (json['average'] as num?)?.toDouble() ?? 0,
        count: (json['count'] as num?)?.toInt() ?? 0,
      );
}
