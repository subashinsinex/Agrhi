import 'package:agrhi/views/shared/publishing_terms_dialog.dart';
import 'package:agrhi/views/shared/screen_state_notice.dart';
import 'package:agrhi/core/errors/app_failure.dart';
import 'package:agrhi/views/shared/load_error_notice.dart';
import 'package:agrhi/models/post_upload_task.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:agrhi/views/features/community/community_post_card.dart';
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
const _kCatIcons = <String, IconData>{
  'all': Icons.apps_rounded,
  'general': Icons.forum_rounded,
  'crop_disease': Icons.bug_report_rounded,
  'tips': Icons.lightbulb_rounded,
  'weather': Icons.cloud_rounded,
  'market': Icons.trending_up_rounded,
  'equipment': Icons.agriculture_rounded,
};

// ─── Main Screen ──────────────────────────────────────────────────────────────
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({
    super.key,
    this.loadPosts = CommunityService.getPosts,
  });

  final Future<List<Map<String, dynamic>>> Function({
    int page,
    int limit,
    String? category,
  })
  loadPosts;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _generation = SessionCoordinator.instance.generation;
  final _safety = UserSafetyService.instance;

  List<Map<String, dynamic>> _posts = [];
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
      : '${AppConstants.baseUrl.replaceAll('/api', '')}$p';
  String _videoStreamUrl(String? m) {
    if (m == null || m.isEmpty) return '';
    return '${AppConstants.baseUrl}/community/stream/${m.split('/').last}';
  }

  void _onFeedScroll() {
    if (_feedScrollController.position.pixels >=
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
      final posts = await CommunityService.getMyPosts();
      if (!mounted || !_safety.isCurrent(_generation)) return;
      setState(() {
        _myPosts = posts;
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
    if (!_deletingPostIds.add(postId)) return;
    try {
      final ok = await _showDeleteDialog();
      if (!mounted || ok != true) return;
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

  void _openComments(Map<String, dynamic> post) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CommentsSheet(
        post: post,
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
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: CustomAppBar(
        showOnlineStatus: true,
        title: 'Community',
        actions: [
          AppBarActionButton(
            tooltip: 'Create post',
            icon: Icons.add_comment_outlined,
            color: AppColors.primaryGreen,
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.push(
                context,
                smoothPageRoute(const CreatePostScreen()),
              );
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.primaryGreen,
          unselectedLabelColor: AppColors.textPrimary,
          indicatorColor: AppColors.primaryGreen,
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
      body: Column(
        children: [
          const UploadingPostBanner(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [_buildFeedTab(), _buildMyPostsTab()],
            ),
          ),
        ],
      ),
    );
  }

  // ── Feed Tab ────────────────────────────────────────────────────────────────

  Widget _buildFeedTab() {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              for (final category in _categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: _selectedCategory == category['value'],
                    label: SmartReTranslator(text: category['label']!),
                    onSelected: (selected) {
                      if (!selected) return;
                      HapticFeedback.selectionClick();
                      _refreshFeed(category: category['value']);
                    },
                    avatar: Icon(
                      _kCatIcons[category['value']] ?? Icons.circle,
                      size: 16,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 1),
        Expanded(
          child: _isLoading && _posts.isEmpty
              ? Center(
                  child: CircularProgressIndicator(
                    color: AppColors.primaryGreen,
                  ),
                )
              : _posts.isEmpty && _feedError != null
              ? Center(child: _feedNotice(_feedError!, _refreshFeed))
              : _posts.isEmpty
              ? RefreshIndicator(
                  onRefresh: _refreshFeed,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      _buildEmptyState(
                        icon: Icons.people_outline,
                        title: 'No posts yet',
                        subtitle:
                            'Be the first to share something with the farming community!',
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _refreshFeed(),
                  color: AppColors.primaryGreen,
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    key: const PageStorageKey<String>('community-feed'),
                    controller: _feedScrollController,
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    itemCount:
                        _posts.length +
                        (_isLoadingMore || _pageError != null ? 1 : 0) +
                        (_feedError != null || _isLoading ? 1 : 0),
                    itemBuilder: (_, index) {
                      final showStatus = _feedError != null || _isLoading;
                      if (showStatus && index == 0) {
                        final error = _feedError;
                        return error == null
                            ? const LinearProgressIndicator()
                            : _feedNotice(
                                error,
                                _refreshFeed,
                                previouslyLoaded: true,
                              );
                      }
                      final i = showStatus ? index - 1 : index;
                      if (i == _posts.length) {
                        final error = _pageError;
                        if (error != null) return _feedNotice(error, _loadMore);
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primaryGreen,
                            ),
                          ),
                        );
                      }
                      final post = _posts[i];
                      final postId = post['id'];
                      return CommunityPostCard(
                        key: ValueKey(postId),
                        post: post,
                        fullUrl: _fullUrl,
                        videoStreamUrl: _videoStreamUrl,
                        toInt: _toInt,
                        onLike: () => _toggleLike(_toInt(postId)),
                        onComment: () => _openComments(post),
                        onReport: () => showReportContentDialog(
                          context,
                          contentType: 'community_post',
                          contentId: postId.toString(),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  // ── My Posts Tab ─────────────────────────────────────────────────────────────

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

  Widget _buildMyPostsTab() {
    if (_isLoadingMyPosts && !_myPostsLoaded) {
      return Center(
        child: CircularProgressIndicator(color: AppColors.primaryGreen),
      );
    }
    if (_myPosts.isEmpty && _myPostsError != null) {
      return Center(child: _feedNotice(_myPostsError!, _loadMyPosts));
    }
    if (_myPostsLoaded && _myPosts.isEmpty) {
      return _buildEmptyState(
        icon: Icons.post_add_rounded,
        title: 'No posts yet',
        subtitle: 'Share something with the farming community!',
      );
    }
    return RefreshIndicator(
      onRefresh: _loadMyPosts,
      color: AppColors.primaryGreen,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_isLoadingMyPosts)
            const SliverToBoxAdapter(child: LinearProgressIndicator()),
          if (_myPostsError case final error?)
            SliverToBoxAdapter(
              child: _feedNotice(error, _loadMyPosts, previouslyLoaded: true),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(2),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (_, i) => _buildMyPostTile(_myPosts[i], i),
                childCount: _myPosts.length,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 2,
                mainAxisSpacing: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMyPostTile(Map<String, dynamic> post, int index) {
    final mediaUrl = post['media_url'] as String?;
    final mediaType = post['media_type'] as String? ?? 'none';
    final hasImage = mediaUrl != null && mediaType == 'image';
    final isVideo = mediaType == 'video';
    final thumbUrl = isVideo && post['video_thumbnail'] != null
        ? _fullUrl(post['video_thumbnail'] as String)
        : null;

    return GestureDetector(
      onTap: () => _openMyPostDetail(post, index),
      onLongPress: () => _showMyPostOptions(post, _toInt(post['id']), index),
      child: Stack(
        fit: StackFit.expand,
        children: [
          hasImage
              ? Image.network(
                  _fullUrl(mediaUrl),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _postTilePlaceholder(post),
                )
              : isVideo && thumbUrl != null
              ? Image.network(
                  thumbUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _postTilePlaceholder(post),
                )
              : _postTilePlaceholder(post),
          if (isVideo)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _postTilePlaceholder(Map<String, dynamic> post) {
    final content = post['content'] as String? ?? '';
    return Container(
      color: AppColors.primaryGreen.withOpacity(0.08),
      padding: const EdgeInsets.all(6),
      child: Center(
        child: SmartReTranslator(
          text: content.substring(0, content.length.clamp(0, 60)),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: AppColors.textPrimary),
        ),
      ),
    );
  }

  void _openMyPostDetail(Map<String, dynamic> post, int index) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MyPostDetailSheet(
        post: post,
        fullUrl: _fullUrl,
        videoStreamUrl: _videoStreamUrl,
        toInt: _toInt,
        onEdit: () async {
          Navigator.pop(context);
          final result = await Navigator.push(
            context,
            smoothPageRoute(EditPostScreen(post: post)),
          );
          if (result == true) await _refreshAllPosts();
        },
        onDelete: () async {
          Navigator.pop(context);
          await _deleteMyPost(_toInt(post['id']));
        },
        onComment: () => _openComments(post),
      ),
    );
  }

  void _showMyPostOptions(Map<String, dynamic> post, int postId, int index) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.edit_outlined,
                  color: AppColors.primaryGreen,
                ),
              ),
              title: const SmartReTranslator(
                text: 'Edit Post',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () async {
                Navigator.pop(context);
                final result = await Navigator.push(
                  context,
                  smoothPageRoute(EditPostScreen(post: post)),
                );
                if (result == true) await _refreshAllPosts();
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.errorColor.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.delete_outline, color: AppColors.errorColor),
              ),
              title: SmartReTranslator(
                text: 'Delete Post',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.errorColor,
                ),
              ),
              onTap: () async {
                Navigator.pop(context);
                await _deleteMyPost(postId);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) => ScreenStateNotice(icon: icon, title: title, message: subtitle);
}

// ─── Post Card ────────────────────────────────────────────────────────────────

class _MyPostDetailSheet extends StatelessWidget {
  final Map<String, dynamic> post;
  final String Function(String?) fullUrl;
  final String Function(String?) videoStreamUrl;
  final int Function(dynamic) toInt;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onComment;

  const _MyPostDetailSheet({
    required this.post,
    required this.fullUrl,
    required this.videoStreamUrl,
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
                    icon: const Icon(
                      Icons.edit_outlined,
                      color: AppColors.primaryGreen,
                      size: 22,
                    ),
                    onPressed: onEdit,
                  ),
                  IconButton(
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
                    child: Row(
                      children: [
                        Row(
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
                        const SizedBox(width: 20),
                        GestureDetector(
                          onTap: onComment,
                          child: Row(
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
  const _CommentsSheet({required this.post, required this.onCommentAdded});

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
      final comments = await CommunityService.getComments(
        _toInt(widget.post['id']),
      );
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
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        height: MediaQuery.of(context).size.height * 0.78,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Title bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: AppColors.primaryGreen,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: SmartReTranslator(
                      text: 'Comments',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryGreen.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_comments.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryGreen,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // List
            Expanded(
              child: _isLoading
                  ? Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primaryGreen,
                      ),
                    )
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
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 52,
                            color: Colors.grey.shade200,
                          ),
                          const SizedBox(height: 12),
                          SmartReTranslator(
                            text: 'No comments yet. Be the first!',
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      itemCount: _comments.length,
                      itemBuilder: (_, i) => _buildCommentTile(_comments[i], i),
                    ),
            ),
            // Input bar
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: TextField(
                        controller: _commentController,
                        maxLines: 1,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendComment(),
                        decoration: InputDecoration(
                          hintText: _replyToId == null
                              ? 'Write a comment...'
                              : 'Write a reply...',
                          hintStyle: TextStyle(
                            color: Colors.grey.shade400,
                            fontSize: 14,
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _isSending ? null : _sendComment,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _isSending
                            ? Colors.grey.shade300
                            : AppColors.primaryGreen,
                        shape: BoxShape.circle,
                      ),
                      child: _isSending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(
                              Icons.send_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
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

  Widget _buildCommentTile(Map<String, dynamic> c, int index) {
    final isMine = c['is_my_comment'] as bool? ?? false;
    final isReply = c['parent_comment_id'] != null;
    final createdAt = DateTime.tryParse(c['created_at'] ?? '');
    final name = c['author_name'] as String? ?? 'Farmer';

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
              name[0].toUpperCase(),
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
                      Row(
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
                          if (createdAt != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              timeago.format(createdAt),
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.grey.shade400,
                              ),
                            ),
                          ],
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
