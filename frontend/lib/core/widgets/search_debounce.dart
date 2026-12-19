import 'dart:async';

/// Zoekvelden-debounce (350 ms, het app-standaardpatroon): bundelt snelle
/// toetsaanslagen zodat elke afgeronde invoer **één** server-call (of
/// herladen) triggert — de atoom achter de herhaalde
/// `Timer? _searchTimer` + `_searchTimer = Timer(_searchDebounce, _load)`-
/// code in de product-, recepten-, voorraad- en picker-schermen.
///
/// Gebruik:
/// ```dart
/// final _debounce = DebouncedSearch(const Duration(milliseconds: 350), _load);
/// // TextField: onChanged: (_) => _debounce.schedule()
/// // dispose:   _debounce.dispose()
/// ```
class DebouncedSearch {
  DebouncedSearch(this.delay, this.fire);

  /// De stilte-duur voordat [fire] afvuurt.
  final Duration delay;

  /// De actie die na de stilte-duur één keer afvuurt (leest de actuele
  /// zoekterm zelf — de closure wordt bij elk `schedule` niet herbouwd).
  final void Function() fire;

  Timer? _timer;

  /// (Re)start de stilte-timer; elk nieuwe toetsaanslag zet hem op nul.
  void schedule() {
    _timer?.cancel();
    _timer = Timer(delay, fire);
  }

  /// Pendende afvuur annuleren (bv. bij een filter-wissel die al een
  /// eigen reload triggert).
  void cancel() => _timer?.cancel();

  /// Active timer annuleren (bij [dispose] van de widget).
  void dispose() => cancel();
}
