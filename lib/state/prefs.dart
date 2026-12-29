import 'dart:async';

import 'package:flutter/material.dart';

import '../data/store.dart';

enum Sort {
  newest('Newest first'),
  name('By name'),
  songs('Most songs');

  const Sort(this.label);
  final String label;
}

/// What the user chose, and what they searched for last.
class Prefs extends ChangeNotifier {
  Prefs(this._store);

  static const _name = 'prefs';
  static const _maxRecent = 8;

  static Future<Prefs> open(Store store) async {
    final prefs = Prefs(store);
    if (await store.read(_name) case final Map<String, dynamic> saved) {
      prefs._theme = ThemeMode.values.asNameMap()[saved['theme']] ?? ThemeMode.system;
      prefs._sort = Sort.values.asNameMap()[saved['sort']] ?? Sort.newest;
      if (saved['recent'] case final List<dynamic> recent) {
        prefs._recent = recent.whereType<String>().take(_maxRecent).toList();
      }
    }
    return prefs;
  }

  final Store _store;
  ThemeMode _theme = ThemeMode.system;
  Sort _sort = Sort.newest;
  List<String> _recent = const [];

  ThemeMode get theme => _theme;
  Sort get sort => _sort;

  /// The last searches, newest first.
  List<String> get recent => _recent;

  set theme(ThemeMode value) => _change(() => _theme = value);
  set sort(Sort value) => _change(() => _sort = value);

  void searched(String query) => _change(() {
    final others = _recent.where((q) => q.toLowerCase() != query.toLowerCase());
    _recent = [query, ...others].take(_maxRecent).toList();
  });

  void forgetSearches() => _change(() => _recent = const []);

  void _change(VoidCallback change) {
    change();
    notifyListeners();
    unawaited(_store.write(_name, {'theme': _theme.name, 'sort': _sort.name, 'recent': _recent}));
  }
}
