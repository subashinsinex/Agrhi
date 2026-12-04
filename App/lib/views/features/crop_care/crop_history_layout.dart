part of 'crop_history_screen.dart';

const _historyCanvas = Color(0xFFF3F5EF);
const _historyInk = Color(0xFF183B2B);
const _historyBorder = Color(0xFFDCE4D8);
const _historyGreenTint = Color(0xFFE9F0E5);

extension _CropHistoryLayout on _CropHistoryScreenState {
  Widget _buildHistory(BuildContext context) {
    if (!_sameAccount) return const _HistorySignedOut();
    final query = _search.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? _crops
        : _crops.where((crop) => crop.matches(query)).toList();
    return Scaffold(
      backgroundColor: _historyCanvas,
      appBar: const CustomAppBar(
        title: 'Crop History',
        foregroundColor: _historyInk,
        showOnlineStatus: true,
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, size) {
            final inset = size.maxWidth > 712
                ? (size.maxWidth - 680) / 2
                : 16.0;
            return RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (_crops.isNotEmpty) ...[
                    _box(inset, _CropOverview(crops: _crops), bottom: 14),
                    _box(inset, _searchField(), bottom: 10),
                  ],
                  if (_loading)
                    _box(
                      inset,
                      const LinearProgressIndicator(
                        semanticsLabel: 'Loading crop history',
                        minHeight: 3,
                      ),
                      bottom: 10,
                    ),
                  if (_error case final error?)
                    _box(
                      inset,
                      LoadErrorNotice(message: error, onRetry: _load),
                      bottom: 8,
                    ),
                  if (visible.isEmpty && !_loading && _error == null)
                    _box(
                      inset,
                      _HistoryEmpty(
                        searching: query.isNotEmpty,
                        clearSearch: _clearSearch,
                      ),
                    ),
                  if (visible.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 0, inset, 24),
                      sliver: SliverList.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final crop = visible[index];
                          final year = crop.harvest?.year;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (index == 0 ||
                                  year != visible[index - 1].harvest?.year)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    2,
                                    8,
                                    2,
                                    7,
                                  ),
                                  child: _Heading(
                                    year?.toString() ?? 'No harvest date',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _CropRow(
                                  crop: crop,
                                  onTap: () => _openDetails(crop),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _searchField() => TextField(
    controller: _search,
    onChanged: _searchChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hint: const SmartReTranslator(
        text: 'Search by crop or survey number',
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
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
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
}

Widget _box(double inset, Widget child, {double bottom = 0}) => SliverPadding(
  padding: EdgeInsets.fromLTRB(inset, 0, inset, bottom),
  sliver: SliverToBoxAdapter(child: child),
);

class _CropOverview extends StatelessWidget {
  const _CropOverview({required this.crops});

  final List<_PastCrop> crops;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final year = DateTime.now().year;
    final harvestsThisYear = crops
        .where(
          (crop) =>
              crop.status.toLowerCase() == 'harvested' &&
              crop.harvest?.year == year,
        )
        .length;
    final cropTypes = {
      for (final crop in crops)
        if (crop.name != 'Unknown crop') crop.name.toLowerCase(),
    }.length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _historyInk,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          _Heading(
            'Past crop records',
            style: text.titleLarge,
            color: Colors.white,
          ),
          const Divider(height: 1, color: Color(0xFF587263)),
          LayoutBuilder(
            builder: (context, space) {
              final itemWidth = (space.maxWidth - 20) / 3;
              final stack =
                  itemWidth < MediaQuery.textScalerOf(context).scale(72);
              final measures = [
                (crops.length, 'Inactive crops'),
                (harvestsThisYear, 'Harvested this year'),
                (cropTypes, 'Distinct crops'),
              ];
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (value, label) in measures)
                    SizedBox(
                      width: stack ? space.maxWidth : itemWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            value.toString(),
                            style: text.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SmartReTranslator(
                            text: label,
                            style: text.bodySmall?.copyWith(
                              color: const Color(0xFFDBE8D9),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CropRow extends StatelessWidget {
  const _CropRow({required this.crop, required this.onTap});

  final _PastCrop crop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Panel(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _historyGreenTint,
                borderRadius: BorderRadius.all(Radius.circular(11)),
              ),
              child: SizedBox(
                width: 42,
                height: 42,
                child: Icon(Icons.eco_outlined, color: AppColors.primaryGreen),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                SmartReTranslator(
                  text: crop.name,
                  style: text.titleMedium?.copyWith(
                    color: _historyInk,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    if (crop.survey case final survey?)
                      Text.rich(
                        TextSpan(
                          children: [
                            const WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: SmartReTranslator(text: 'Survey '),
                            ),
                            TextSpan(text: survey),
                          ],
                        ),
                        style: text.bodySmall,
                      ),
                    if (crop.harvest case final harvest?)
                      Text(
                        MaterialLocalizations.of(
                          context,
                        ).formatShortDate(harvest),
                        style: text.bodySmall,
                      ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    if (crop.type case final type?)
                      SmartReTranslator(text: type, style: text.bodySmall),
                    if (crop.pending) const _PendingSync(),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.chevron_right_rounded, size: 22, color: _historyInk),
        ],
      ),
    );
  }
}

class _CropHistoryDetails extends StatefulWidget {
  const _CropHistoryDetails({required this.crop, required this.reactivate});

  final _PastCrop crop;
  final Future<bool> Function(BuildContext) reactivate;

  @override
  State<_CropHistoryDetails> createState() => _CropHistoryDetailsState();
}

class _CropHistoryDetailsState extends State<_CropHistoryDetails> {
  bool _busy = false;

  Future<void> _reactivate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final changed = await widget.reactivate(context);
      if (changed && mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final crop = widget.crop;
    final text = Theme.of(context).textTheme;
    final localizations = MaterialLocalizations.of(context);
    final area = crop.area;
    return Scaffold(
      backgroundColor: _historyCanvas,
      appBar: const CustomAppBar(
        title: 'Crop details',
        foregroundColor: _historyInk,
        showOnlineStatus: false,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 7,
                      children: [
                        _Heading(crop.name, style: text.headlineSmall),
                        if (crop.type case final type?)
                          SmartReTranslator(text: type),
                        Wrap(
                          spacing: 12,
                          runSpacing: 5,
                          children: [
                            SmartReTranslator(
                              text: crop.status,
                              style: text.bodyMedium?.copyWith(
                                color: AppColors.primaryGreen,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (crop.pending) const _PendingSync(),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _DetailSection(
                    title: 'Growing timeline',
                    rows: [
                      (
                        'Planted',
                        crop.planted == null
                            ? null
                            : localizations.formatShortDate(crop.planted!),
                      ),
                      (
                        'Harvest date',
                        crop.harvest == null
                            ? null
                            : localizations.formatShortDate(crop.harvest!),
                      ),
                      if (crop.duration case final duration?)
                        ('Crop duration', '$duration days'),
                    ],
                  ),
                  _DetailSection(
                    title: 'Field details',
                    rows: [
                      ('Survey number', crop.survey),
                      (
                        'Field size',
                        area != null && area.isFinite
                            ? '${area.toStringAsFixed(1)} acres'
                            : null,
                      ),
                      ('Soil type', crop.soil),
                    ],
                  ),
                  if (_busy)
                    const LinearProgressIndicator(
                      minHeight: 3,
                      semanticsLabel: 'Reactivating crop',
                    ),
                  if (crop.id.isNotEmpty)
                    FilledButton(
                      onPressed: _busy ? null : _reactivate,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: AppColors.primaryWhite,
                      ),
                      child: const SmartReTranslator(text: 'Reactivate crop'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.rows});

  final String title;
  final List<(String, String?)> rows;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          _Heading(title, style: text.titleMedium),
          for (final (label, value) in rows)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SmartReTranslator(text: label, style: text.bodyMedium),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.end,
                    child: value == null
                        ? const SmartReTranslator(
                            text: 'Not recorded',
                            textAlign: TextAlign.end,
                          )
                        : Text(value),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PendingSync extends StatelessWidget {
  const _PendingSync();

  @override
  Widget build(BuildContext context) => SmartReTranslator(
    text: 'Pending sync',
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: const Color(0xFF805000),
      fontWeight: FontWeight.w700,
    ),
  );
}

class _HistoryEmpty extends StatelessWidget {
  const _HistoryEmpty({required this.searching, required this.clearSearch});

  final bool searching;
  final VoidCallback clearSearch;

  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        _Heading(
          searching ? 'No matching crops' : 'No crop history yet',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SmartReTranslator(
          text: searching
              ? 'Try a different crop name, variety, or survey number.'
              : 'Crops will appear here when they move out of your active list.',
        ),
        if (searching)
          TextButton(
            onPressed: clearSearch,
            child: const SmartReTranslator(text: 'Clear search'),
          ),
      ],
    ),
  );
}

class _HistorySignedOut extends StatelessWidget {
  const _HistorySignedOut();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: _historyCanvas,
    appBar: CustomAppBar(title: 'Crop History', showOnlineStatus: false),
    body: Center(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: SmartReTranslator(text: 'Sign in again to see crop history.'),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.style, this.color = _historyInk});

  final String title;
  final TextStyle? style;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: SmartReTranslator(
      text: title,
      style: style?.copyWith(color: color, fontWeight: FontWeight.w800),
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: const EdgeInsets.all(13), child: child);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _historyBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}
