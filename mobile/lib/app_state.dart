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

  Future<void> updateProfile(SkinProfile value) async {
    await store.saveProfile(value);
    profile = value;
    notifyListeners();
  }

  Future<void> save(AssessmentResult result) async {
    await store.save(result);
    saved = await store.saved();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await store.delete(id);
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
