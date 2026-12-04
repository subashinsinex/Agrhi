import 'package:agrhi/views/shared/publishing_terms_dialog.dart';
import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/models/post_upload_task.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:agrhi/views/features/community/community_post_card.dart';
import 'package:agrhi/views/features/community/community_member_screen.dart';
import 'package:agrhi/core/utils/colors.dart';
import 'package:agrhi/core/utils/constants.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:agrhi/services/community_service.dart';
import 'package:agrhi/controllers/post_upload_controller.dart';
import 'package:agrhi/views/features/community/uploading_post_banner.dart';
import 'package:agrhi/views/features/community/create_post_screen.dart';
import 'package:agrhi/views/features/community/edit_post_screen.dart';
import 'package:agrhi/views/shared/report_content_dialog.dart';
import 'package:agrhi/views/shared/user_safety_actions.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/core/utils/page_transitions.dart';

// ─── Category Config ──────────────────────────────────────────────────────────
const _communityCanvas = Color(0xFFF3F5EF);
const _communityInk = Color(0xFF183B2B);
const _communityMuted = Color(0xFF465649);
const _communityBorder = Color(0xFFDCE4D8);
const _communityTint = Color(0xFFE9F0E5);

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({
    super.key,
    this.loadPosts = CommunityService.getPosts,
    this.loadMyPosts = CommunityService.getMyPosts,
    this.loadComments = CommunityService.getComments,
    this.loadMember = CommunityService.getMember,
  });

  final Future<List<Map<String, dynamic>>> Function({
    int page,
    int limit,
    String? category,
  })
  loadPosts;
  final Future<List<Map<String, dynamic>>> Function() loadMyPosts;
  final Future<List<Map<String, dynamic>>> Function(int) loadComments;
  final Future<CommunityMemberPage> Function(int, int) loadMember;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _generation = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;

  List<Map<String, dynamic>> _posts = [];
  Map<String, String> _feedMediaHeaders = const {};
  Map<String, String> _myMediaHeaders = const {};
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String _selectedCategory = 'all';
  static const _pageSize = 10;
  int _currentPage = 0;
  int _feedRequest = 0;
  AppFailure? _feedError;
  AppFailure? _pageError;
  AppFailure? _myPostsError;
  bool _hasMore = true;
  final _feedScrollController = ScrollController();

  List<Map<String, dynamic>> _myPosts = [];
  bool _isLoadingMyPosts = false;
  bool _myPostsLoaded = false;
  int _lastKnownDoneCount = 0;
  final Set<int> _likingPostIds = {};
  final Set<int> _deletingPostIds = {};

  static const _categories = [
    {'value': 'all', 'label': 'All'},
    {'value': 'general', 'label': 'General'},
    {'value': 'crop_disease', 'label': 'Disease'},
    {'value': 'tips', 'label': 'Tips'},
    {'value': 'weather', 'label': 'Weather'},
    {'value': 'market', 'label': 'Market'},
    {'value': 'equipment', 'label': 'Equipment'},
  ];

  @override
  void initState() {
    super.initState();
    _safety.changes.addListener(_onVisibilityChanged);
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      if (_tabController.index == 1 &&
          !_myPostsLoaded &&
          _myPostsError == null) {
        _loadMyPosts();
      }
    });
    _refreshFeed();
    _feedScrollController.addListener(_onFeedScroll);
    PostUploadController.instance.addListener(_onUploadManagerChanged);
  }

  void _onUploadManagerChanged() {
    if (!mounted) return;
    final doneCount = PostUploadController.instance.activeTasks
        .where((t) => t.phase == UploadPhase.done)
        .length;
    if (doneCount > _lastKnownDoneCount) {
      _refreshAllPosts();
    }
    _lastKnownDoneCount = doneCount;
  }

  @override
  void dispose() {
    _safety.changes.removeListener(_onVisibilityChanged);
    PostUploadController.instance.removeListener(_onUploadManagerChanged);
    _tabController.dispose();
    _feedScrollController.dispose();
    super.dispose();
  }

  void _onVisibilityChanged() {
    if (!mounted) return;
    setState(() {
      _posts = [];
      _currentPage = 0;
      _hasMore = false;
      if (!_safety.isCurrent(_generation)) _myPosts = [];
    });
    _refreshFeed(category: _selectedCategory);
  }

  int _toInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  String _fullUrl(String? p) => (p == null || p.isEmpty)
      ? ''
      : '${AppConstants.baseUrl.replaceFirst(RegExp(r'/api$'), '')}${p.startsWith('/') ? p : '/$p'}';
  String _videoStreamUrl(String? m) {
    if (m == null || m.isEmpty) return '';
    return '${AppConstants.baseUrl}/community/stream/${m.split('/').last}';
  }

  void _onFeedScroll() {
    if (_feedScrollController.hasClients &&
        _feedScrollController.position.pixels >=
            _feedScrollController.position.maxScrollExtent - 300 &&
        !_isLoadingMore &&
        !_isLoading &&
        _feedError == null &&
        _pageError == null &&
        _hasMore) {
      _loadMore();
    }
  }

  Future<void> _refreshAllPosts() async {
    await _refreshFeed();
    await _loadMyPosts();
  }

  Future<void> _refreshFeed({String? category}) async {
    if (!mounted ||
        !_safety.isCurrent(_generation) ||
        (_isLoading && category == null)) {
      return;
    }
    final request = ++_feedRequest;
    setState(() {
      _isLoading = true;
      _isLoadingMore = false;
      _feedError = null;
      _pageError = null;
      if (category != null) {
        _selectedCategory = category;
        _posts = [];
        _currentPage = 0;
        _hasMore = false;
      }
    });
    await _loadFeedPage(request, 1);
  }

  Future<void> _loadMore() async {
    if (!mounted ||
        !_safety.isCurrent(_generation) ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore ||
        _feedError != null) {
      return;
    }
    setState(() {
      _isLoadingMore = true;
      _pageError = null;
    });
    await _loadFeedPage(_feedRequest, _currentPage + 1);
  }

  Future<void> _loadFeedPage(int request, int page) async {
    try {
      final posts = await widget.loadPosts(
        page: page,
        limit: _pageSize,
        category: _selectedCategory == 'all' ? null : _selectedCategory,
      );
      final headers = await CommunityService.mediaHeaders(posts);
      if (!mounted ||
          !_safety.isCurrent(_generation) ||
          request != _feedRequest) {
        return;
      }
      final merged = page == 1 ? <Map<String, dynamic>>[] : [..._posts];
      final ids = {for (final post in merged) post['id'].toString()};
      for (final post in posts) {
        if (ids.add(post['id'].toString())) merged.add(post);
      }
      setState(() {
        _posts = merged;
        if (page == 1 || headers.isNotEmpty) _feedMediaHeaders = headers;
        _currentPage = page;
        _hasMore = posts.length == _pageSize;
      });
    } catch (error) {
      if (!mounted || request != _feedRequest) return;
      setState(() {
        if (page == 1) {
          _feedError = AppFailure.from(error);
        } else {
          _pageError = AppFailure.from(error);
        }
      });
    } finally {
      if (mounted && request == _feedRequest) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _loadMyPosts() async {
    if (!mounted || !_safety.isCurrent(_generation) || _isLoadingMyPosts) {
      return;
    }
    setState(() {
      _isLoadingMyPosts = true;
      _myPostsError = null;
    });
    try {
      final posts = await widget.loadMyPosts();
      final headers = await CommunityService.mediaHeaders(posts);
      if (!mounted || !_safety.isCurrent(_generation)) return;
      setState(() {
        _myPosts = posts;
        _myMediaHeaders = headers;
        _myPostsLoaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _myPostsError = AppFailure.from(error));
    } finally {
      if (mounted) setState(() => _isLoadingMyPosts = false);
    }
  }

  Future<void> _toggleLike(int postId) async {
    if (!_safety.isCurrent(_generation)) return;
    final index = _posts.indexWhere((post) => _toInt(post['id']) == postId);
    if (index < 0) return;
    final post = _posts[index];
    if (!_likingPostIds.add(postId)) return;

    final wasLiked = post['is_liked_by_me'] as bool? ?? false;
    final count = _toInt(post['likes_count']);
    setState(() {
      _posts[index]['is_liked_by_me'] = !wasLiked;
      _posts[index]['likes_count'] = count + (wasLiked ? -1 : 1);
    });
    try {
      final result = await CommunityService.toggleLike(postId);
      if (!mounted) return;
      final currentIndex = _posts.indexWhere(
        (item) => _toInt(item['id']) == postId,
      );
      if (currentIndex < 0) return;
      final serverLiked = result['liked'] as bool? ?? !wasLiked;
      final current = _posts[currentIndex];
      final currentLiked = current['is_liked_by_me'] as bool? ?? false;
      if (serverLiked != currentLiked) {
        setState(() {
          current['is_liked_by_me'] = serverLiked;
          current['likes_count'] =
              _toInt(current['likes_count']) + (serverLiked ? 1 : -1);
        });
      }
    } catch (_) {
      if (!mounted) return;
      final currentIndex = _posts.indexWhere(
        (item) => _toInt(item['id']) == postId,
      );
      if (currentIndex >= 0 && identical(_posts[currentIndex], post)) {
        setState(() {
          _posts[currentIndex]['is_liked_by_me'] = wasLiked;
          _posts[currentIndex]['likes_count'] = count;
        });
      }
      _showSnackBar('Could not update like. Please try again.', isError: true);
    } finally {
      _likingPostIds.remove(postId);
    }
  }

  Future<void> _deleteMyPost(int postId) async {
    if (!_safety.isCurrent(_generation) || !_deletingPostIds.add(postId)) {
      return;
    }
    try {
      final ok = await _showDeleteDialog();
      if (!mounted || ok != true || !_safety.isCurrent(_generation)) return;
      await CommunityService.deletePost(postId);
      if (!mounted) return;
      setState(() {
        _myPosts.removeWhere((post) => _toInt(post['id']) == postId);
        _posts.removeWhere((p) => _toInt(p['id']) == postId);
      });
      _showSnackBar('Post deleted');
    } catch (_) {
      if (!mounted) return;
      _showSnackBar('Failed to delete post', isError: true);
    } finally {
      _deletingPostIds.remove(postId);
    }
  }

  Future<bool?> _showDeleteDialog() => showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const SmartReTranslator(
        text: 'Delete Post',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
      content: const SmartReTranslator(
        text: 'Are you sure you want to delete this post?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: SmartReTranslator(
            text: 'Cancel',
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.errorColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const SmartReTranslator(
            text: 'Delete',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ],
    ),
  );

  void _openComments(Map<String, dynamic> post, {VoidCallback? onAdded}) {
    if (!_safety.isCurrent(_generation)) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _communityCanvas,
      builder: (_) => _CommentsSheet(
        post: post,
        loadComments: widget.loadComments,
        onCommentAdded: () {
          if (!mounted) return;
          final id = _toInt(post['id']);
          final matches = {
            ..._posts.where((p) => _toInt(p['id']) == id),
            ..._myPosts.where((p) => _toInt(p['id']) == id),
          };
          setState(() {
            for (final record in matches) {
              record['comments_count'] = _toInt(record['comments_count']) + 1;
            }
          });
          onAdded?.call();
        },
      ),
    );
  }

  void _showSnackBar(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError
                  ? Icons.error_outline_rounded
                  : Icons.check_circle_outline_rounded,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SmartReTranslator(
                text: msg,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: isError
            ? AppColors.errorColor
            : AppColors.primaryGreen,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  // ── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final sameAccount = _safety.isCurrent(_generation);
    return Scaffold(
      backgroundColor: _communityCanvas,
      resizeToAvoidBottomInset: false,
      appBar: CustomAppBar(
        title: 'Community',
        foregroundColor: _communityInk,
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primaryGreen,
          unselectedLabelColor: _communityMuted,
          indicatorColor: AppColors.primaryGreen,
          indicatorWeight: 3,
          dividerColor: _communityBorder,
          tabs: [
            for (final label in ['Feed', 'My posts'])
              Tab(
                height: 24 + MediaQuery.textScalerOf(context).scale(16) * 1.5,
                child: SmartReTranslator(
                  text: label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: sameAccount
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: TabBarView(
                    controller: _tabController,
                    children: [_buildFeedTab(), _buildMyPostsTab()],
                  ),
                ),
              )
            : const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: SmartReTranslator(
                    text: 'Sign in again to see Community.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
      ),
    );
  }

  void _createPost() {
    if (!_safety.isCurrent(_generation)) return;
    HapticFeedback.lightImpact();
    Navigator.push(context, smoothPageRoute(const CreatePostScreen()));
  }

  void _openMember(int postId) {
    if (!_safety.isCurrent(_generation)) return;
    Navigator.push(
      context,
      smoothPageRoute(
        CommunityMemberScreen(
          sourcePostId: postId,
          loadMember: widget.loadMember,
          fullUrl: _fullUrl,
          videoStreamUrl: _videoStreamUrl,
          onComments: (post, onAdded) => _openComments(post, onAdded: onAdded),
        ),
      ),
    );
  }

  Widget _buildFeedTab() => RefreshIndicator(
    onRefresh: _refreshFeed,
    color: AppColors.primaryGreen,
    child: CustomScrollView(
      key: const PageStorageKey<String>('community-feed'),
      controller: _feedScrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        const SliverToBoxAdapter(child: UploadingPostBanner()),
        SliverToBoxAdapter(child: _topicFilters()),
        if (_isLoading)
          const SliverToBoxAdapter(
            child: LinearProgressIndicator(
              minHeight: 3,
              semanticsLabel: 'Loading community posts',
            ),
          ),
        if (_feedError case final error?)
          SliverToBoxAdapter(
            child: _feedNotice(
              error,
              _refreshFeed,
              previouslyLoaded: _posts.isNotEmpty,
            ),
          ),
        if (!_isLoading && _feedError == null && _posts.isEmpty)
          SliverToBoxAdapter(
            child: _buildEmptyState(
              icon: Icons.forum_outlined,
              title: _selectedCategory == 'all'
                  ? 'No posts yet'
                  : 'No posts in this topic',
              subtitle: 'Share a question or an update with the community.',
            ),
          ),
        SliverList.builder(
          itemCount: _posts.length,
          itemBuilder: (context, index) {
            final post = _posts[index];
            final postId = post['id'];
            return CommunityPostCard(
              key: ValueKey(postId),
              post: post,
              fullUrl: _fullUrl,
              videoStreamUrl: _videoStreamUrl,
              toInt: _toInt,
              onLike: () => _toggleLike(_toInt(postId)),
              mediaHeaders: _feedMediaHeaders,
              onAuthor: post['author_user_id'] is String
                  ? () => _openMember(_toInt(postId))
                  : null,
              onComment: () => _openComments(post),
              onReport: () => showReportContentDialog(
                context,
                contentType: 'community_post',
                contentId: postId.toString(),
              ),
            );
          },
        ),
        if (_pageError case final error?)
          SliverToBoxAdapter(child: _feedNotice(error, _loadMore))
        else if (_isLoadingMore)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: LinearProgressIndicator(
                minHeight: 3,
                semanticsLabel: 'Loading more posts',
              ),
            ),
          )
        else if (_hasMore && !_isLoading && _feedError == null)
          SliverToBoxAdapter(
            child: Center(
              child: TextButton(
                onPressed: _loadMore,
                child: const SmartReTranslator(text: 'Load more posts'),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    ),
  );

  Widget _topicFilters() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
    child: Row(
      spacing: 6,
      children: [
        for (final category in _categories)
          ChoiceChip(
            selected: _selectedCategory == category['value'],
            label: SmartReTranslator(text: category['label']!),
            backgroundColor: Colors.white,
            selectedColor: AppColors.primaryGreen,
            labelStyle: TextStyle(
              color: _selectedCategory == category['value']
                  ? Colors.white
                  : _communityInk,
            ),
            checkmarkColor: Colors.white,
            side: BorderSide(
              color: _selectedCategory == category['value']
                  ? AppColors.primaryGreen
                  : _communityBorder,
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            onSelected: (selected) {
              if (!selected) return;
              HapticFeedback.selectionClick();
              _refreshFeed(category: category['value']);
            },
          ),
      ],
    ),
  );

  Widget _feedNotice(
    AppFailure error,
    VoidCallback retry, {
    bool previouslyLoaded = false,
  }) {
    final message = identical(error, AppFailure.offline)
        ? 'You are offline. Check your connection and try again.'
        : 'Could not load posts. Please try again.';
    return LoadErrorNotice(
      message: previouslyLoaded
          ? '$message Showing previously loaded posts.'
          : message,
      onRetry: retry,
    );
  }

  Widget _buildMyPostsTab() => RefreshIndicator(
    onRefresh: _loadMyPosts,
    color: AppColors.primaryGreen,
    child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        const SliverToBoxAdapter(child: UploadingPostBanner()),
        SliverToBoxAdapter(child: _PostComposerLink(onTap: _createPost)),
        if (_isLoadingMyPosts)
          const SliverToBoxAdapter(
            child: LinearProgressIndicator(
              minHeight: 3,
              semanticsLabel: 'Loading your posts',
            ),
          ),
        if (_myPostsError case final error?)
          SliverToBoxAdapter(
            child: _feedNotice(
              error,
              _loadMyPosts,
              previouslyLoaded: _myPosts.isNotEmpty,
            ),
          ),
        if (_myPostsLoaded && _myPosts.isEmpty && _myPostsError == null)
          SliverToBoxAdapter(
            child: _buildEmptyState(
              icon: Icons.post_add_rounded,
              title: 'You haven’t posted yet',
              subtitle: 'Your posts will appear here.',
            ),
          ),
        SliverList.builder(
          itemCount: _myPosts.length,
          itemBuilder: (context, index) => _buildMyPostTile(_myPosts[index]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    ),
  );

  Widget _buildMyPostTile(Map<String, dynamic> post) {
    final mediaType = post['media_type'] as String?;
    final thumbnail = switch (mediaType) {
      'image' => post['media_url'] as String?,
      'video' => post['video_thumbnail'] as String?,
      _ => null,
    };
    final icon = switch (mediaType) {
      'image' => Icons.image_outlined,
      'video' => Icons.play_arrow_rounded,
      _ => Icons.article_outlined,
    };
    final content = post['content'] as String? ?? '';
    final category = _categories
        .where((item) => item['value'] == post['category'])
        .firstOrNull?['label'];
    final created = DateTime.tryParse(post['created_at']?.toString() ?? '');
    final theme = Theme.of(context).textTheme;
    final postId = _toInt(post['id']);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: _communityBorder),
        ),
        child: InkWell(
          onTap: () => _openMyPostDetail(post),
          onLongPress: () => _showMyPostOptions(post, postId),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 8),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 52,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: ColoredBox(
                      color: _communityTint,
                      child: thumbnail == null || thumbnail.isEmpty
                          ? Icon(icon, color: AppColors.primaryGreen)
                          : Image.network(
                              _fullUrl(thumbnail),
                              headers: _myMediaHeaders,
                              fit: BoxFit.cover,
                              cacheWidth:
                                  (52 * MediaQuery.devicePixelRatioOf(context))
                                      .ceil(),
                              errorBuilder: (_, _, _) =>
                                  Icon(icon, color: AppColors.primaryGreen),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      SmartReTranslator(
                        text: content.trim().isNotEmpty
                            ? content
                            : (mediaType == 'video'
                                  ? 'Video post'
                                  : 'Photo post'),
                        style: theme.titleSmall?.copyWith(
                          color: _communityInk,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 3,
                        children: [
                          if (category != null)
                            SmartReTranslator(
                              text: category,
                              style: theme.bodySmall,
                            ),
                          if (created != null)
                            Text(
                              timeago.format(created),
                              style: theme.bodySmall,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Post options',
                  onPressed: () => _showMyPostOptions(post, postId),
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: _communityInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openMyPostDetail(Map<String, dynamic> post) {
    if (!_safety.isCurrent(_generation)) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: _communityCanvas,
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: SessionCoordinator.instance.accountChanges,
        builder: (_, generation, child) =>
            generation == _generation ? child! : const SizedBox.shrink(),
        child: _MyPostDetailSheet(
          post: post,
          fullUrl: _fullUrl,
          videoStreamUrl: _videoStreamUrl,
          mediaHeaders: _myMediaHeaders,
          toInt: _toInt,
          onEdit: () async {
            Navigator.pop(context);
            await _editPost(post);
          },
          onDelete: () async {
            Navigator.pop(context);
            await _deleteMyPost(_toInt(post['id']));
          },
          onComment: () => _openComments(post),
        ),
      ),
    );
  }

  Future<void> _showMyPostOptions(Map<String, dynamic> post, int postId) async {
    if (!_safety.isCurrent(_generation)) return;
    final action = await showModalBottomSheet<_MyPostAction>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: _communityCanvas,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(
                  Icons.edit_outlined,
                  color: AppColors.primaryGreen,
                ),
                title: const SmartReTranslator(text: 'Edit post'),
                onTap: () => Navigator.pop(context, _MyPostAction.edit),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.errorColor,
                ),
                title: const SmartReTranslator(text: 'Delete post'),
                onTap: () => Navigator.pop(context, _MyPostAction.delete),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || !_safety.isCurrent(_generation)) return;
    switch (action) {
      case _MyPostAction.edit:
        await _editPost(post);
      case _MyPostAction.delete:
        await _deleteMyPost(postId);
      case null:
        break;
    }
  }

  Future<void> _editPost(Map<String, dynamic> post) async {
    if (!mounted || !_safety.isCurrent(_generation)) return;
    final result = await Navigator.push(
      context,
      smoothPageRoute(EditPostScreen(post: post)),
    );
    if (result == true && mounted) await _refreshAllPosts();
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) => ScreenStateNotice(icon: icon, title: title, message: subtitle);
}

// ─── Post Card ────────────────────────────────────────────────────────────────

class _PostComposerLink extends StatelessWidget {
  const _PostComposerLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Material(
        color: _communityInk,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                const ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xFF375B44),
                      borderRadius: BorderRadius.all(Radius.circular(11)),
                    ),
                    child: SizedBox.square(
                      dimension: 42,
                      child: Icon(Icons.edit_note_rounded, color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      SmartReTranslator(
                        text: 'Create a post',
                        style: theme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SmartReTranslator(
                        text: 'Share a question or a farm update.',
                        style: theme.bodySmall?.copyWith(
                          color: const Color(0xFFDCE8D8),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _MyPostAction { edit, delete }

class _MyPostDetailSheet extends StatelessWidget {
  final Map<String, dynamic> post;
  final String Function(String?) fullUrl;
  final String Function(String?) videoStreamUrl;
  final Map<String, String> mediaHeaders;
  final int Function(dynamic) toInt;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onComment;

  const _MyPostDetailSheet({
    required this.post,
    required this.fullUrl,
    required this.videoStreamUrl,
    required this.mediaHeaders,
    required this.toInt,
    required this.onEdit,
    required this.onDelete,
    required this.onComment,
  });

  @override
  Widget build(BuildContext context) {
    final mediaUrl = post['media_url'] as String?;
    final mediaType = post['media_type'] as String? ?? 'none';
    final hasImage = mediaUrl != null && mediaType == 'image';
    final isVideo = mediaType == 'video';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (_, sc) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppColors.primaryGreen.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.article_outlined,
                      color: AppColors.primaryGreen,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: SmartReTranslator(
                      text: 'My Post',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit post',
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppColors.primaryGreen,
                      size: 22,
                    ),
                    onPressed: onEdit,
                  ),
                  IconButton(
                    tooltip: 'Delete post',
                    icon: Icon(
                      Icons.delete_outline,
                      color: AppColors.errorColor,
                      size: 22,
                    ),
                    onPressed: onDelete,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: sc,
                padding: const EdgeInsets.all(16),
                children: [
                  if (hasImage)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        fullUrl(mediaUrl),
                        headers: mediaHeaders,
                        height: 260,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(),
                      ),
                    ),
                  if (isVideo && mediaUrl != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: CommunityInlineVideo(
                        videoUrl: fullUrl(mediaUrl),
                        mediaHeaders: mediaHeaders,
                        thumbnailUrl: post['video_thumbnail'] != null
                            ? fullUrl(post['video_thumbnail'] as String)
                            : null,
                        duration: toInt(post['video_duration']),
                      ),
                    ),
                  const SizedBox(height: 16),
                  SmartReTranslator(
                    text: post['content'] as String? ?? '',
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.favorite_rounded,
                              size: 18,
                              color: Colors.redAccent,
                            ),
                            const SizedBox(width: 5),
                            SmartReTranslator(
                              text: '${toInt(post['likes_count'])} likes',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        GestureDetector(
                          onTap: onComment,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 18,
                                color: AppColors.primaryGreen,
                              ),
                              const SizedBox(width: 5),
                              SmartReTranslator(
                                text:
                                    '${toInt(post['comments_count'])} comments',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  color: AppColors.primaryGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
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

// ─── Comments Sheet ───────────────────────────────────────────────────────────

class _CommentsSheet extends StatefulWidget {
  final Map<String, dynamic> post;
  final VoidCallback onCommentAdded;
  final Future<List<Map<String, dynamic>>> Function(int) loadComments;

  const _CommentsSheet({
    required this.post,
    required this.loadComments,
    required this.onCommentAdded,
  });

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _generation = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;
  int _visibilityRequest = 0;
  List<Map<String, dynamic>> _comments = [];
  bool _isLoading = false;
  AppFailure? _loadError;
  final Set<int> _deletingCommentIds = {};
  bool _isSending = false;
  int? _replyToId;
  final _commentController = TextEditingController();
  final _scrollController = ScrollController();

  int _toInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  @override
  void initState() {
    super.initState();
    _safety.changes.addListener(_refreshVisibility);
    _loadComments();
  }

  @override
  void dispose() {
    _safety.changes.removeListener(_refreshVisibility);
    _commentController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _refreshVisibility() {
    if (!mounted) return;
    setState(() {
      _visibilityRequest++;
      _comments = [];
      _replyToId = null;
      _isLoading = false;
      _isSending = false;
    });
    if (!_safety.isCurrent(_generation)) _commentController.clear();
    _loadComments();
  }

  Future<void> _loadComments() async {
    if (!mounted ||
        !_safety.isCurrent(_generation) ||
        _isLoading ||
        _isSending) {
      return;
    }
    final request = _visibilityRequest;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final comments = await widget.loadComments(_toInt(widget.post['id']));
      if (!mounted ||
          !_safety.isCurrent(_generation) ||
          request != _visibilityRequest) {
        return;
      }
      setState(() => _comments = comments);
    } catch (error) {
      if (mounted && request == _visibilityRequest) {
        setState(() => _loadError = AppFailure.from(error));
      }
    } finally {
      if (mounted && request == _visibilityRequest) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _sendComment() async {
    final text = _commentController.text.trim();
    if (!mounted ||
        !_safety.isCurrent(_generation) ||
        text.isEmpty ||
        _isSending ||
        _isLoading) {
      return;
    }
    final request = _visibilityRequest;
    final replyId = _replyToId;
    setState(() => _isSending = true);
    try {
      final comment = await withPublishingTerms(
        context,
        () => CommunityService.addComment(
          postId: _toInt(widget.post['id']),
          content: text,
          parentCommentId: replyId,
        ),
      );
      if (!mounted ||
          !_safety.isCurrent(_generation) ||
          request != _visibilityRequest) {
        return;
      }
      if (_commentController.text.trim() == text) _commentController.clear();
      setState(() {
        _comments.add({
          ...comment,
          'parent_comment_id': replyId,
          'author_name': 'You',
          'author_pic': null,
          'is_my_comment': true,
        });
        _isSending = false;
        if (_replyToId == replyId) _replyToId = null;
      });
      widget.onCommentAdded();
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted && _scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: SmartReTranslator(
            text: 'Could not send your comment. Please try again.',
          ),
        ),
      );
    }
  }

  Future<void> _deleteComment(int commentId) async {
    if (!_deletingCommentIds.add(commentId)) return;
    try {
      await CommunityService.deleteComment(
        postId: _toInt(widget.post['id']),
        commentId: commentId,
      );
      if (!mounted) return;
      setState(
        () => _comments.removeWhere(
          (comment) => _toInt(comment['id']) == commentId,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const SmartReTranslator(text: 'Failed to delete comment'),
          backgroundColor: AppColors.errorColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      _deletingCommentIds.remove(commentId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sameAccount = _safety.isCurrent(_generation);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.9,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: SmartReTranslator(
                          text: 'Comments',
                          style: text.titleLarge?.copyWith(
                            color: _communityInk,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close comments',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: _communityInk,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: _communityBorder),
              Expanded(
                child: !sameAccount
                    ? const ScreenStateNotice(
                        icon: Icons.lock_outline_rounded,
                        title: 'Sign in again',
                        message: 'Sign in to see comments.',
                      )
                    : _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _loadError != null
                    ? Center(
                        child: LoadErrorNotice(
                          message: identical(_loadError, AppFailure.offline)
                              ? 'You are offline. Check your connection and try again.'
                              : 'Could not load comments. Please try again.',
                          onRetry: _loadComments,
                        ),
                      )
                    : _comments.isEmpty
                    ? const ScreenStateNotice(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'No comments yet',
                        message: 'Start the conversation below.',
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        itemCount: _comments.length,
                        itemBuilder: (_, i) => _buildCommentTile(_comments[i]),
                      ),
              ),
              if (sameAccount)
                Material(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_replyToId != null)
                          Row(
                            children: [
                              const Expanded(
                                child: SmartReTranslator(
                                  text: 'Replying to a comment',
                                  style: TextStyle(color: _communityMuted),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Cancel reply',
                                onPressed: () =>
                                    setState(() => _replyToId = null),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ],
                          ),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _commentController,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => _sendComment(),
                                decoration: InputDecoration(
                                  hint: SmartReTranslator(
                                    text: _replyToId == null
                                        ? 'Write a comment…'
                                        : 'Write a reply…',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  filled: true,
                                  fillColor: _communityCanvas,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'Send comment',
                              onPressed: _isSending || _isLoading
                                  ? null
                                  : _sendComment,
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                minimumSize: const Size.square(48),
                              ),
                              icon: _isSending
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.send_rounded, size: 20),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCommentTile(Map<String, dynamic> c) {
    final isMine = c['is_my_comment'] as bool? ?? false;
    final isReply = c['parent_comment_id'] != null;
    final createdAt = DateTime.tryParse(c['created_at'] ?? '');
    final author = (c['author_name'] as String? ?? '').trim();
    final name = author.isEmpty ? 'Farmer' : author;

    return Container(
      margin: EdgeInsets.only(left: isReply ? 32 : 0, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Avatar
          CircleAvatar(
            radius: 16,
            backgroundColor: isMine
                ? AppColors.primaryGreen.withOpacity(0.15)
                : Colors.grey.shade200,
            child: Text(
              name.characters.first.toUpperCase(),
              style: TextStyle(
                color: isMine ? AppColors.primaryGreen : Colors.grey.shade600,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  decoration: BoxDecoration(
                    color: isMine
                        ? AppColors.primaryGreen.withOpacity(0.06)
                        : Colors.grey.shade100,
                    borderRadius: const BorderRadius.only(
                      topRight: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                      bottomRight: Radius.circular(16),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SmartReTranslator(
                            text: isMine ? 'You' : name,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: isMine
                                  ? AppColors.primaryGreen
                                  : AppColors.textPrimary,
                            ),
                          ),
                          if (createdAt != null)
                            Text(
                              timeago.format(createdAt),
                              style: TextStyle(
                                fontSize: 10,
                                color: _communityMuted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      SmartReTranslator(
                        text: c['content'] as String? ?? '',
                        style: const TextStyle(fontSize: 14, height: 1.4),
                      ),
                      if (!isReply) ...[
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () =>
                              setState(() => _replyToId = _toInt(c['id'])),
                          child: const Text(
                            'Reply',
                            style: TextStyle(
                              color: AppColors.primaryGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isMine)
            GestureDetector(
              onTap: () => _deleteComment(_toInt(c['id'])),
              child: Padding(
                padding: const EdgeInsets.only(left: 6, top: 4),
                child: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: Colors.red.shade300,
                ),
              ),
            ),
          if (!isMine)
            IconButton(
              tooltip: 'Report comment',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.flag_outlined, size: 18),
              onPressed: () => showReportContentDialog(
                context,
                contentType: 'community_comment',
                contentId: c['id'].toString(),
              ),
            ),
          if (!isMine && c['author_user_id'] is String)
            UserSafetyActions(
              userId: c['author_user_id'] as String,
              sourceType: 'community_comment',
              sourceId: c['id'].toString(),
            ),
        ],
      ),
    );
  }
}
