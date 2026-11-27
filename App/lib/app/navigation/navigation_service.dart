import 'package:flutter/material.dart';
import 'package:agrhi/core/utils/routes.dart';

class NavigationService {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static NavigatorState? get navigator => navigatorKey.currentState;

  static void navigateToLogin(BuildContext context) {
    Navigator.pushNamedAndRemoveUntil(
      context,
      Routes.login,
      (Route<dynamic> route) => false,
    );
  }

  static void navigateToDashboard(
    BuildContext context, {
    Future<void>? profileRefresh,
  }) {
    Navigator.pushNamedAndRemoveUntil(
      context,
      Routes.dashboard,
      (Route<dynamic> route) => false,
      arguments: profileRefresh,
    );
  }

  static void navigateToSignup(BuildContext context) {
    Navigator.pushNamed(context, Routes.signup);
  }

  static void openNotification(
    NavigatorState navigator,
    String payload, {
    bool hasTokens = true,
  }) {
    final destination = switch (payload) {
      Routes.login => Routes.login,
      Routes.signup => Routes.signup,
      _ => hasTokens ? Routes.dashboard : Routes.login,
    };
    navigator.pushNamedAndRemoveUntil(destination, (_) => false);
    if (payload == Routes.modelManager && hasTokens) {
      navigator.pushNamed(Routes.modelManager);
    }
  }
}
