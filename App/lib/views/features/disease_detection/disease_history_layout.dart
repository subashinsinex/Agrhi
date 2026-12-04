part of 'disease_history_screen.dart';

const _historyBackground = Color(0xFFF3F5EF);
const _historyInk = Color(0xFF183B2B);
const _historyBorder = Color(0xFFDCE4D8);
const _historyDisclaimer =
    'AI results are for reference only. Accuracy depends on image quality and conditions. Always consult an expert before taking action. AGRHI is not liable for crop losses based on these predictions.';

typedef _PhotoLoader =
    Future<String?> Function(DiseaseHistoryItem, bool Function());

extension _HistoryLayout on _DiseaseHistoryScreenState {
  Widget _buildHistory(BuildContext context) {
    return Scaffold(
      backgroundColor: _historyBackground,
      appBar: AppBar(
        title: const SmartReTranslator(
          text: 'Detection History',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        foregroundColor: _historyInk,
        backgroundColor: _historyBackground,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: AppSystemUi.overlayStyle,
        actions: [
          IconButton(
            tooltip: 'New scan',
            onPressed: _active ? _newScan : null,
            icon: const Icon(Icons.add_a_photo_outlined),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: !_sameAccount
            ? const Center(
                child: SmartReTranslator(
                  text: 'Sign in again to see detection history.',
                ),
              )
            : LayoutBuilder(
                builder: (context, view) {
                  final inset = view.maxWidth > 712
                      ? (view.maxWidth - 680) / 2
                      : 16.0;
                  return RefreshIndicator(
                    onRefresh: _reload,
                    child: CustomScrollView(
                      controller: _scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        _historyBox(inset, const _HistoryHero(), top: 6),
                        _historyBox(inset, _searchField(), top: 12, bottom: 8),
                        if (_error case final error?)
                          SliverToBoxAdapter(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 712,
                                ),
                                child: LoadErrorNotice(
                                  message: _items.isEmpty
                                      ? error
                                      : 'Could not refresh history. Showing saved results.',
                                  onRetry: _reload,
                                ),
                              ),
                            ),
                          ),
                        if (_loading)
                          _historyBox(
                            inset,
                            const LinearProgressIndicator(
                              minHeight: 3,
                              semanticsLabel: 'Loading saved scans',
                            ),
                            bottom: 12,
                          ),
                        if (!_loading && _error == null && _items.isEmpty)
                          _historyBox(
                            inset,
                            _HistoryEmpty(
                              searching: _query.isNotEmpty,
                              onTap: _query.isNotEmpty
                                  ? _clearSearch
                                  : _newScan,
                            ),
                            top: 4,
                          ),
                        if (_items.isNotEmpty)
                          SliverPadding(
                            padding: EdgeInsets.symmetric(horizontal: inset),
                            sliver: SliverList.builder(
                              itemCount: _items.length,
                              itemBuilder: (context, index) {
                                final item = _items[index];
                                final firstOfDay =
                                    index == 0 ||
                                    !DateUtils.isSameDay(
                                      item.date,
                                      _items[index - 1].date,
                                    );
                                return Column(
                                  key: ValueKey(item.id),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (firstOfDay)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          2,
                                          10,
                                          2,
                                          7,
                                        ),
                                        child: _historyGroupHeading(
                                          context,
                                          item.date,
                                        ),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: _HistoryRow(
                                        item: item,
                                        loadImage: _loadImage,
                                        onTap: () => _openDetails(item),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        if (_pageFailed)
                          SliverToBoxAdapter(
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 712,
                                ),
                                child: LoadErrorNotice(
                                  message: 'Could not load more scans.',
                                  onRetry: _loadMore,
                                ),
                              ),
                            ),
                          )
                        else if (_loadingMore)
                          _historyBox(
                            inset,
                            const LinearProgressIndicator(
                              minHeight: 3,
                              semanticsLabel: 'Loading more scans',
                            ),
                            top: 8,
                            bottom: 8,
                          )
                        else if (_hasMore && !_loading && _error == null)
                          _historyBox(
                            inset,
                            Center(
                              child: TextButton(
                                onPressed: _loadMore,
                                child: const SmartReTranslator(
                                  text: 'Load more scans',
                                ),
                              ),
                            ),
                          ),
                        if (_items.isNotEmpty)
                          _historyBox(
                            inset,
                            const _HistoryDisclaimer(),
                            top: 10,
                          ),
                        const SliverToBoxAdapter(child: SizedBox(height: 82)),
                      ],
                    ),
                  );
                },
              ),
      ),
      floatingActionButton:
          _sameAccount &&
              _showScrollToTop &&
              MediaQuery.viewInsetsOf(context).bottom == 0
          ? FloatingActionButton.small(
              heroTag: null,
              tooltip: 'Back to latest scans',
              onPressed: _scrollToTop,
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              child: const Icon(Icons.arrow_upward_rounded),
            )
          : null,
    );
  }

  Widget _searchField() => TextField(
    controller: _search,
    onChanged: _searchChanged,
    onSubmitted: (_) => _reload(),
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hint: const SmartReTranslator(
        text: 'Search crops, diseases or severity',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      prefixIcon: const Icon(
        Icons.search_rounded,
        color: AppColors.primaryGreen,
      ),
      suffixIcon: _search.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Clear search',
              onPressed: _clearSearch,
              icon: const Icon(Icons.close_rounded),
            ),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _historyBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _historyBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
      ),
    ),
  );

  Widget _historyGroupHeading(BuildContext context, DateTime? date) {
    final style = Theme.of(context).textTheme.titleSmall?.copyWith(
      color: _historyInk,
      fontWeight: FontWeight.w800,
    );
    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final relative = date == null
        ? 'Date unavailable'
        : DateUtils.isSameDay(date, today)
        ? 'Today'
        : DateUtils.isSameDay(date, yesterday)
        ? 'Yesterday'
        : null;
    return Semantics(
      header: true,
      child: relative != null
          ? SmartReTranslator(text: relative, style: style)
          : Text(
              MaterialLocalizations.of(context).formatMediumDate(date!),
              style: style,
            ),
    );
  }
}

Widget _historyBox(
  double inset,
  Widget child, {
  double top = 0,
  double bottom = 0,
}) => SliverPadding(
  padding: EdgeInsets.fromLTRB(inset, top, inset, bottom),
  sliver: SliverToBoxAdapter(child: child),
);

class _HistoryHero extends StatelessWidget {
  const _HistoryHero();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: _historyInk,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/images/dashboard_bg.jpg',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                cacheWidth: 1200,
                excludeFromSemantics: true,
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                    colors: [Color(0xF9142F23), Color(0xAD142F23)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 5,
                children: [
                  Semantics(
                    header: true,
                    child: SmartReTranslator(
                      text: 'Saved crop scans',
                      style: text.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SmartReTranslator(
                    text: 'Review your Plant Doctor results and photos.',
                    style: text.bodyMedium?.copyWith(
                      color: const Color(0xFFE7F0E0),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty({required this.searching, required this.onTap});

  final bool searching;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _HistoryPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        _HistoryHeading(searching ? 'No matching scans' : 'No saved scans yet'),
        SmartReTranslator(
          text: searching
              ? 'Try a different crop, disease, or severity.'
              : 'Start a scan in Plant Doctor. Saved results will appear here.',
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: onTap,
            child: SmartReTranslator(
              text: searching ? 'Clear search' : 'Open Plant Doctor',
            ),
          ),
        ),
      ],
    ),
  );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.item,
    required this.loadImage,
    required this.onTap,
  });

  final DiseaseHistoryItem item;
  final _PhotoLoader loadImage;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final date = item.date;
    return _HistoryPanel(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HistoryPhoto(item: item, loadImage: loadImage, thumbnail: true),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                SmartReTranslator(
                  text: item.plantName,
                  style: theme.titleMedium?.copyWith(
                    color: _historyInk,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SmartReTranslator(
                  text: item.prediction,
                  style: theme.bodyMedium,
                ),
                Wrap(
                  spacing: 9,
                  runSpacing: 3,
                  children: [
                    if (date != null)
                      Text(
                        TimeOfDay.fromDateTime(date).format(context),
                        style: theme.bodySmall,
                      ),
                    if (item.confidencePercent case final value?)
                      Text(
                        value,
                        style: theme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    if (item.severity.toLowerCase() != 'unknown')
                      SmartReTranslator(
                        text: item.severity,
                        style: theme.bodySmall,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          const Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: _historyInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryDetails extends StatelessWidget {
  const _HistoryDetails({required this.item, required this.loadImage});

  final DiseaseHistoryItem item;
  final _PhotoLoader loadImage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final date = item.date;
    final percent = item.confidencePercent;
    return Scaffold(
      backgroundColor: _historyBackground,
      appBar: AppBar(
        title: const SmartReTranslator(
          text: 'Scan details',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        foregroundColor: _historyInk,
        backgroundColor: _historyBackground,
        systemOverlayStyle: AppSystemUi.overlayStyle,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _HistoryPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        SmartReTranslator(
                          text: item.plantName,
                          style: theme.titleMedium,
                        ),
                        Semantics(
                          header: true,
                          child: SmartReTranslator(
                            text: item.prediction,
                            style: theme.headlineSmall?.copyWith(
                              color: _historyInk,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (date != null)
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(date),
                                style: theme.bodySmall,
                              ),
                              Text(
                                TimeOfDay.fromDateTime(date).format(context),
                                style: theme.bodySmall,
                              ),
                            ],
                          ),
                        const Divider(height: 12),
                        Wrap(
                          spacing: 22,
                          runSpacing: 8,
                          children: [
                            _HistoryMetric(
                              label: 'Severity',
                              value: SmartReTranslator(text: item.severity),
                            ),
                            if (percent != null)
                              _HistoryMetric(
                                label: 'Model confidence',
                                value: Text(percent),
                              ),
                          ],
                        ),
                        if (percent != null)
                          ExcludeSemantics(
                            child: LinearProgressIndicator(
                              value: item.confidence,
                              minHeight: 4,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _HistoryPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 9,
                      children: [
                        const _HistoryHeading('Scan photo'),
                        _HistoryPhoto(item: item, loadImage: loadImage),
                      ],
                    ),
                  ),
                  if (item.remedies.isNotEmpty)
                    _HistoryGuidance(title: 'Remedies', items: item.remedies),
                  if (item.preventions.isNotEmpty)
                    _HistoryGuidance(
                      title: 'Prevention',
                      items: item.preventions,
                    ),
                  if (item.remedies.isEmpty && item.preventions.isEmpty)
                    const _HistoryPanel(
                      child: SmartReTranslator(
                        text:
                            'No remedies or prevention information is available for this scan.',
                      ),
                    ),
                  const _HistoryDisclaimer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryMetric extends StatelessWidget {
  const _HistoryMetric({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        SmartReTranslator(text: label, style: theme.bodySmall),
        DefaultTextStyle.merge(
          style: theme.titleSmall?.copyWith(
            color: _historyInk,
            fontWeight: FontWeight.w800,
          ),
          child: value,
        ),
      ],
    );
  }
}

class _HistoryGuidance extends StatelessWidget {
  const _HistoryGuidance({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) => _HistoryPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        _HistoryHeading(title),
        for (final item in items)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ExcludeSemantics(
                child: Icon(
                  Icons.circle,
                  size: 7,
                  color: AppColors.primaryGreen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: SmartReTranslator(text: item)),
            ],
          ),
      ],
    ),
  );
}

class _HistoryPhoto extends StatefulWidget {
  const _HistoryPhoto({
    required this.item,
    required this.loadImage,
    this.thumbnail = false,
  });

  final DiseaseHistoryItem item;
  final _PhotoLoader loadImage;
  final bool thumbnail;

  @override
  State<_HistoryPhoto> createState() => _HistoryPhotoState();
}

class _HistoryPhotoState extends State<_HistoryPhoto> {
  String? _path;
  bool _loading = true;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _HistoryPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item) {
      _loading = true;
      _path = null;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    bool current() => mounted && request == _request;
    String? path;
    try {
      path = await widget.loadImage(widget.item, current);
    } catch (_) {
      // The scan remains readable when its photo is missing or offline.
    }
    if (current()) {
      setState(() {
        _path = path;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final thumbnail = widget.thumbnail;
    final path = _path;
    if (!thumbnail && path == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFE9F0E5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 96),
          child: _placeholder(),
        ),
      );
    }
    return SizedBox(
      width: thumbnail ? 54 : double.infinity,
      height: thumbnail ? 54 : 230,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(thumbnail ? 10 : 12),
        child: ColoredBox(
          color: const Color(0xFFE9F0E5),
          child: path == null
              ? _placeholder()
              : LayoutBuilder(
                  builder: (context, space) => Image.file(
                    File(path),
                    fit: thumbnail ? BoxFit.cover : BoxFit.contain,
                    cacheWidth:
                        (space.maxWidth *
                                MediaQuery.devicePixelRatioOf(context))
                            .ceil(),
                    semanticLabel: 'Saved crop photo',
                    excludeFromSemantics: thumbnail,
                    errorBuilder: (context, error, stack) => _placeholder(),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _placeholder() {
    final icon = Icon(
      Icons.image_outlined,
      size: widget.thumbnail ? 22 : 29,
      color: AppColors.primaryGreen,
    );
    if (widget.thumbnail) return ExcludeSemantics(child: Center(child: icon));

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            icon,
            SmartReTranslator(
              text: _loading ? 'Loading saved photo' : 'Photo unavailable',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryPanel extends StatelessWidget {
  const _HistoryPanel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: _historyBorder),
    );
    final content = Padding(padding: const EdgeInsets.all(12), child: child);
    return Material(
      color: Colors.white,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

class _HistoryHeading extends StatelessWidget {
  const _HistoryHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: SmartReTranslator(
      text: text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: _historyInk,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _HistoryDisclaimer extends StatelessWidget {
  const _HistoryDisclaimer();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.info_outline_rounded,
          color: AppColors.primaryGreen,
          size: 17,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SmartReTranslator(
            text: _historyDisclaimer,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
}
