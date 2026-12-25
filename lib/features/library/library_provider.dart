import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import 'library_service.dart';

class ToViewState {
  final bool isLoading;
  final String? error;
  final List<VideoSummary> items;

  const ToViewState({
    this.isLoading = false,
    this.error,
    this.items = const [],
  });

  ToViewState copyWith({
    bool? isLoading,
    String? error,
    bool clearError = false,
    List<VideoSummary>? items,
  }) {
    return ToViewState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      items: items ?? this.items,
    );
  }
}

class ToViewNotifier extends StateNotifier<ToViewState> {
  final LibraryService _service;

  ToViewNotifier(this._service) : super(const ToViewState()) {
    load();
  }

  Future<void> load() async {
    if (!mounted) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final items = await _service.getToViewList();
      if (!mounted) return;
      state = state.copyWith(isLoading: false, items: items);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> remove(VideoSummary video) async {
    final aid = video.aid;
    if (aid == null) return;
    await _service.deleteFromToView(aid);
    if (!mounted) return;
    state = state.copyWith(
      items: state.items.where((v) => v.aid != aid).toList(),
    );
  }
}

final toViewProvider =
    StateNotifierProvider.autoDispose<ToViewNotifier, ToViewState>((ref) {
      return ToViewNotifier(ref.read(libraryServiceProvider));
    });

class HistoryState {
  final bool isLoading;
  final String? error;
  final List<VideoSummary> items;
  final int max;
  final int viewAt;
  final String business;
  final bool hasMore;

  const HistoryState({
    this.isLoading = false,
    this.error,
    this.items = const [],
    this.max = 0,
    this.viewAt = 0,
    this.business = '',
    this.hasMore = true,
  });

  HistoryState copyWith({
    bool? isLoading,
    String? error,
    bool clearError = false,
    List<VideoSummary>? items,
    int? max,
    int? viewAt,
    String? business,
    bool? hasMore,
  }) {
    return HistoryState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      items: items ?? this.items,
      max: max ?? this.max,
      viewAt: viewAt ?? this.viewAt,
      business: business ?? this.business,
      hasMore: hasMore ?? this.hasMore,
    );
  }
}

class HistoryNotifier extends StateNotifier<HistoryState> {
  final LibraryService _service;

  HistoryNotifier(this._service) : super(const HistoryState()) {
    load();
  }

  Future<void> load() async {
    if (!mounted) return;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      items: const [],
      max: 0,
      viewAt: 0,
      business: '',
      hasMore: true,
    );
    try {
      final result = await _service.getHistory();
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        items: result.items,
        max: result.max,
        viewAt: result.viewAt,
        business: result.business,
        hasMore: result.hasMore,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || !state.hasMore || !mounted) return;
    state = state.copyWith(isLoading: true);
    try {
      final result = await _service.getHistory(
        max: state.max,
        viewAt: state.viewAt,
        business: state.business,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        items: [...state.items, ...result.items],
        max: result.max,
        viewAt: result.viewAt,
        business: result.business,
        hasMore: result.hasMore,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

final historyProvider =
    StateNotifierProvider.autoDispose<HistoryNotifier, HistoryState>((ref) {
      return HistoryNotifier(ref.read(libraryServiceProvider));
    });
