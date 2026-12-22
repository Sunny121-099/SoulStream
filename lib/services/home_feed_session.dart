/// Keeps a Home feed stable for one app session. Background candidates only
/// replace an empty feed; populated feeds change via an explicit action.
class HomeFeedSession<T extends Object> {
  HomeFeedSession(this.fingerprint, {this.offerKeys});

  final Object Function(T) fingerprint;
  final Iterable<Object> Function(T visible, T next)? offerKeys;
  final _dismissedOffers = <Object>{};
  T? _visible;
  T? _pending;

  T? get visible => _visible;
  T? get pending => _pending;

  /// Returns false if the offer did not change the visible or pending state.
  bool offer(T next, {bool eligible = true}) {
    final current = _visible;
    if (current == null) {
      replace(next);
      return true;
    }
    final key = fingerprint(next);
    if (!eligible || key == fingerprint(current) ||
        _keys(current, next).every(_dismissedOffers.contains)) {
      if (_pending == null) return false;
      _pending = null;
      return true;
    }
    final waiting = _pending;
    if (waiting != null && fingerprint(waiting) == key) return false;
    _pending = next;
    return true;
  }

  Iterable<Object> _keys(T visible, T next) =>
      offerKeys?.call(visible, next) ?? [fingerprint(next)];

  /// Dismisses this offer without changing the currently visible feed.
  bool dismissPending() {
    final current = _visible;
    final waiting = _pending;
    if (current == null || waiting == null) return false;
    _dismissedOffers.addAll(_keys(current, waiting));
    _pending = null;
    return true;
  }

  void replace(T next) {
    _dismissedOffers.clear();
    _visible = next;
    _pending = null;
  }

  void clear() {
    _dismissedOffers.clear();
    _visible = null;
    _pending = null;
  }
}

/// A new order of the same entries isn't a new list worth prompting for.
bool hasNewRecommendationIds(Iterable<String> visible, Iterable<String> next) {
  final known = visible.where((id) => id.isNotEmpty).toSet();
  return next.any((id) => id.isNotEmpty && !known.contains(id));
}
