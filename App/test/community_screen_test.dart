import 'package:agrhi/controllers/connectivity_controller.dart';
import 'package:agrhi/controllers/language_controller.dart';
import 'package:agrhi/services/community_service.dart';
import 'package:agrhi/services/session_coordinator.dart';
import 'package:agrhi/services/user_safety_service.dart';
import 'package:agrhi/views/features/community/community_member_screen.dart';
import 'package:agrhi/views/features/community/community_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('member profile stays available when following is offline', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        loadMember: (_, _) async => _member(false, followingAvailable: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meera Patel'));
    await tester.pumpAndSettle();

    expect(find.text('An update from my farm.'), findsOneWidget);
    expect(
      find.byTooltip('Community profile options').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Following is temporarily unavailable.'), findsOneWidget);
    expect(find.text('Follow'), findsNothing);
  });

  testWidgets('tapping an author opens their Community profile', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        loadMember: (postId, page) async {
          expect(postId, 1);
          expect(page, 1);
          return _member(false);
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meera Patel'));
    await tester.pumpAndSettle();
    expect(find.text('Community profile'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.text('Farmer'), findsOneWidget);
    expect(find.text('Block user'), findsNothing);
    expect(find.text('An update from my farm.'), findsOneWidget);
    await tester.tap(find.byTooltip('Community profile options'));
    await tester.pumpAndSettle();
    expect(find.text('Block user').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Block user'));
    await tester.pumpAndSettle();
    expect(find.text('Block user?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Community profile options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report user').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Report user').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'follow status updates and visibility changes clear member posts',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var following = false;
      var denied = false;
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => LanguageController(),
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.8)),
              child: child!,
            ),
            home: CommunityMemberScreen(
              sourcePostId: 1,
              fullUrl: (_) => '',
              videoStreamUrl: (_) => '',
              onComments: (_, _) {},
              loadMember: (_, _) async {
                if (denied) {
                  final request = RequestOptions();
                  throw DioException(
                    requestOptions: request,
                    response: Response(
                      requestOptions: request,
                      statusCode: 404,
                    ),
                  );
                }
                return _member(following);
              },
              setFollow: (_, value) async => following = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();
      expect(following, isTrue);
      await tester.tap(find.text('Unfollow'));
      await tester.pumpAndSettle();
      expect(following, isFalse);

      denied = true;
      UserSafetyService.instance.changes.value++;
      await tester.pumpAndSettle();
      expect(find.text('An update from my farm.'), findsNothing);
      expect(
        find.text('This Community member is unavailable.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('topic selection and comments work with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final categories = <String?>[];
    final openedPosts = <int>[];
    await tester.pumpWidget(
      _app(scale: 1.8, onCategory: categories.add, onComments: openedPosts.add),
    );
    await tester.pumpAndSettle();
    expect(categories, [null]);

    final topic = find.widgetWithText(ChoiceChip, 'Tips');
    await tester.ensureVisible(topic);
    await tester.pumpAndSettle();
    await tester.tap(topic);
    await tester.pumpAndSettle();
    expect(categories, [null, 'tips']);
    expect(find.text('Field log from this week.'), findsNothing);
    expect(find.text('How do you plan your planting dates?'), findsOneWidget);

    final comments = find.byTooltip('View comments');
    await tester.ensureVisible(comments);
    await tester.pumpAndSettle();
    await tester.tap(comments);
    await tester.pumpAndSettle();
    expect(openedPosts, [2]);
    expect(find.text('No comments yet'), findsOneWidget);
    expect(find.byTooltip('Send comment').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Close comments'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Report post').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Report post'));
    await tester.pumpAndSettle();
    expect(find.text('Report content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My posts shows management actions without a long press', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('My posts'));
    await tester.pumpAndSettle();
    expect(find.text('Sharing my first harvest update.'), findsOneWidget);

    await tester.tap(find.byTooltip('Post options'));
    await tester.pumpAndSettle();
    expect(find.text('Edit post'), findsOneWidget);
    await tester.tap(find.text('Delete post'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Sharing my first harvest update.'), findsOneWidget);

    await tester.tap(find.text('Sharing my first harvest update.'));
    await tester.pumpAndSettle();
    SessionCoordinator.instance.invalidateAccount();
    await tester.pumpAndSettle();
    expect(find.text('Sharing my first harvest update.'), findsNothing);
    expect(find.text('Sign in again to see Community.'), findsOneWidget);
  });

  testWidgets('only My posts opens the post composer', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.text('Create a post'), findsNothing);
    await tester.tap(find.text('My posts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a post'));
    await tester.pumpAndSettle();
    expect(find.text('New post'), findsOneWidget);
    final share = find.widgetWithText(FilledButton, 'Share');
    expect(tester.widget<FilledButton>(share).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'A new post');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(share).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}

Widget _app({
  double scale = 1,
  ValueChanged<String?>? onCategory,
  ValueChanged<int>? onComments,
  Future<CommunityMemberPage> Function(int, int)? loadMember,
}) {
  SharedPreferences.setMockInitialValues({});
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => LanguageController()),
      ChangeNotifierProvider<ConnectivityController>(
        create: (_) => _CommunityConnectivity(),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF246332)),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: CommunityScreen(
        loadMember: loadMember ?? CommunityService.getMember,
        loadPosts: ({int page = 1, int limit = 10, String? category}) async {
          onCategory?.call(category);
          return [
            if (category == null)
              _post(
                id: 1,
                author: 'Meera Patel',
                content: 'Field log from this week.',
                topic: 'general',
              ),
            if (category == null || category == 'tips')
              _post(
                id: 2,
                author: 'Arun Kumar',
                content: 'How do you plan your planting dates?',
                topic: 'tips',
              ),
          ];
        },
        loadMyPosts: () async => [
          _post(
            id: 3,
            author: 'You',
            content: 'Sharing my first harvest update.',
            topic: 'general',
          )..['is_my_post'] = true,
        ],
        loadComments: (id) async {
          onComments?.call(id);
          return [];
        },
      ),
    ),
  );
}

CommunityMemberPage _member(bool following, {bool followingAvailable = true}) =>
    (
      userId: 'fixture-1',
      name: 'Meera Patel',
      photoUrl: null,
      category: 'Farmer',
      isSelf: false,
      followingAvailable: followingAvailable,
      following: following,
      hasMore: false,
      posts: [
        _post(
          id: 1,
          author: 'Meera Patel',
          content: 'An update from my farm.',
          topic: 'general',
        ),
      ],
    );

Map<String, dynamic> _post({
  required int id,
  required String author,
  required String content,
  required String topic,
}) => {
  'id': id,
  'author_name': author,
  'author_user_id': 'fixture-$id',
  'content': content,
  'category': topic,
  'likes_count': 4,
  'comments_count': 2,
  'created_at': DateTime.now()
      .subtract(const Duration(hours: 3))
      .toIso8601String(),
};

class _CommunityConnectivity extends ChangeNotifier
    implements ConnectivityController {
  @override
  bool get isOnline => true;

  @override
  bool get isSyncing => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
