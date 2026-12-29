import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/backend.dart';
import '../data/models.dart';
import 'library.dart';

/// The search page's words and results. They live outside the page, so they are still there
/// when the user comes back from another page.
class Search extends ChangeNotifier {
  Search(this._library);
  final Library _library;

  /// Grows with every search, so an old answer cannot land under new words.
  int _turn = 0;
  Timer? _slowTimer;

  String? query;
  SearchAnswer? answer;
  String? error;

  /// True when the answer takes long.
  bool isSlow = false;

  @override
  void dispose() {
    _turn = -1;
    _slowTimer?.cancel();
    super.dispose();
  }

  Future<void> start(String words) async {
    final turn = ++_turn;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 15), () {
      isSlow = true;
      notifyListeners();
    });
    query = words;
    answer = null;
    error = null;
    isSlow = false;
    _library.prefs.searched(words);
    notifyListeners();
    SearchAnswer? found;
    String? problem;
    try {
      found = await _library.backend.search(words, cancelled: () => turn != _turn);
    } catch (e) {
      problem = errorText(e);
    }
    if (turn != _turn) return;
    _slowTimer?.cancel();
    if (found != null) _library.found(found);
    answer = found;
    error = problem;
    notifyListeners();
  }

  /// Back to the empty page with the last searches.
  void clear() {
    _turn++;
    _slowTimer?.cancel();
    query = answer = error = null;
    isSlow = false;
    notifyListeners();
  }
}
