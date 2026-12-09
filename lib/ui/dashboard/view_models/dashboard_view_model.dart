import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/dashboard_repository.dart';
import '../../../providers/dashboard_provider.dart';

final dashboardViewModelProvider = Provider.autoDispose<DashboardViewModel>((
  ref,
) {
  final model = DashboardViewModel(ref.watch(dashboardRepositoryProvider));
  ref.onDispose(model.dispose);
  return model;
});

/// ViewModel managing dashboard statistics loading and refresh state.
class DashboardViewModel extends ChangeNotifier {
  DashboardViewModel(this._repository) {
    refresh();
  }

  final DashboardRepository _repository;

  DashboardStats? stats;
  bool loading = true;
  String? error;
  int _request = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final request = ++_request;
    loading = true;
    error = null;
    notifyListeners();

    try {
      final fetched = await _repository.getDashboardStats();
      if (_disposed || request != _request) return;
      stats = fetched;
    } catch (_) {
      if (_disposed || request != _request) return;
      error = 'Unable to load dashboard statistics.';
    }

    if (!_disposed && request == _request) {
      loading = false;
      notifyListeners();
    }
  }
}
