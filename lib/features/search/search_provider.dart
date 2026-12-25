import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models.dart';
import 'search_service.dart';

class SearchState {
  final bool isLoading;
  final String? error;
  final List<VideoSummary> items;
  final int page;
  final bool hasMore;
  final String keyword;
  final SearchOrder order;

  const SearchState({
    this.isLoading = false,
    this.error,
    this.items = const [],
    this.page = 1,
    this.hasMore = false,
    this.keyword = '',
    this.order = SearchOrder.totalrank,
  });

  SearchState copyWith({
    bool? isLoading,
    String? error,
    List<VideoSummary>? items,
    int? page,
    bool? hasMore,
    String? keyword,
    SearchOrder? order,
    bool clearError = false,
  }) {
    return SearchState(
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      items: items ?? this.items,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      keyword: keyword ?? this.keyword,
      order: order ?? this.order,
    );
  }
}

class SearchNotifier extends StateNotifier<SearchState> {
  final SearchService _service;

  SearchNotifier(this._service) : super(const SearchState());

  Future<void> search(String keyword, {SearchOrder? order}) async {
    if (!mounted) return;
    final targetOrder = order ?? state.order;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      items: const [],
      keyword: keyword,
      order: targetOrder,
      page: 1,
      hasMore: false,
    );
    try {
      final result = await _service.searchVideo(
        keyword,
        1,
        order: targetOrder,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        items: result.items,
        hasMore: 1 < result.numPages,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> changeOrder(SearchOrder order) async {
    if (order == state.order) return;
    if (state.keyword.isEmpty) {
      state = state.copyWith(order: order);
      return;
    }
    await search(state.keyword, order: order);
  }

  Future<void> loadMore() async {
    if (state.isLoading || !state.hasMore || !mounted) return;

    state = state.copyWith(isLoading: true);
    final nextPage = state.page + 1;
    try {
      final result = await _service.searchVideo(
        state.keyword,
        nextPage,
        order: state.order,
      );
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        items: [...state.items, ...result.items],
        page: nextPage,
        hasMore: nextPage < result.numPages,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

final searchProvider = StateNotifierProvider<SearchNotifier, SearchState>((
  ref,
) {
  return SearchNotifier(ref.read(searchServiceProvider));
});
