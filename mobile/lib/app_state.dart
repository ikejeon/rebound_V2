import 'package:flutter/foundation.dart';
import 'local_store.dart';
import 'models.dart';

class AppState extends ChangeNotifier {
  final LocalStore store;
  SkinProfile profile = const SkinProfile();
  List<AssessmentResult> saved = [];

  /// Ingredient lists that were not checked yet, by the ID of their product, or
  /// '' for none. The one changed last is at the end.
  Map<String, Json> drafts = {};

  /// Whether photos may be sent to the AI service. Only the user turns this on.
  bool sendsPhotos = false;
  AppState(this.store);
  Future<void> load() async {
    profile = await store.profile();
    saved = await store.saved();
    drafts = await store.drafts();
    sendsPhotos = await store.sendsPhotos();
    notifyListeners();
  }

  /// Keeps an unfinished list; null forgets it. A phone that cannot store it
  /// still has it until the app is closed.
  Future<void> keepDraft(String product, Json? draft) async {
    if (drafts.remove(product) == null && draft == null) return;
    if (draft != null) drafts[product] = draft;
    try {
      await store.keepDraft(product, draft);
    } on Exception {
      // Losing it later is better than an error about something unasked.
    }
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

  /// Remembers whether photos may be sent. No photo is sent on an answer that
  /// cannot be stored.
  Future<void> allowPhotos(bool allowed) async {
    sendsPhotos = allowed;
    notifyListeners();
    try {
      await store.allowPhotos(allowed);
    } catch (_) {
      sendsPhotos = false;
      notifyListeners();
      rethrow;
    }
  }

  /// The ID to save a new [result] under. Products with the same ingredients
  /// can have the same ID from the API, and then only their names differ.
  String idFor(AssessmentResult result) {
    var id = result.id;
    while (saved.any((other) => other.id == id && other.name != result.name)) {
      id = '$id+';
    }
    return id;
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
    drafts = {};
    sendsPhotos = false;
    notifyListeners();
  }
}
