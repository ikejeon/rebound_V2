import 'package:flutter/foundation.dart';
import 'local_store.dart';
import 'models.dart';

class AppState extends ChangeNotifier {
  final LocalStore store;
  SkinProfile profile = const SkinProfile();
  List<AssessmentResult> saved = [];
  AppState(this.store);
  Future<void> load() async {
    profile = await store.profile();
    saved = await store.saved();
    notifyListeners();
  }

  /// Shows the change at once, and takes it back if it cannot be stored.
  Future<void> updateProfile(SkinProfile value) async {
    final previous = profile;
    profile = value;
    notifyListeners();
    try {
      await store.saveProfile(value);
    } catch (_) {
      // A newer change already includes this one, so it must not be undone.
      if (identical(profile, value)) profile = previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> save(AssessmentResult result) async {
    await store.save(result);
    await _reloadSaved();
  }

  /// Removes a saved result and returns a way to undo that.
  Future<Future<void> Function()> remove(String id) async {
    final restore = await store.delete(id);
    await _reloadSaved();
    return () async {
      await restore();
      await _reloadSaved();
    };
  }

  Future<void> _reloadSaved() async {
    saved = await store.saved();
    notifyListeners();
  }

  Future<void> clear() async {
    await store.clear();
    profile = const SkinProfile();
    saved = [];
    notifyListeners();
  }
}
