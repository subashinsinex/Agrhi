import 'package:flutter/material.dart';
import 'package:agrhi/views/shared/splash_screen.dart';
import 'package:agrhi/views/auth/login_screen.dart';
import 'package:agrhi/views/auth/signup_screen.dart';
import 'package:agrhi/views/features/dashboard_screen.dart';
import 'package:agrhi/views/features/disease_detection/model_manager_screen.dart';
import 'package:agrhi/views/features/crop_care/crop_care_screen.dart';

import 'package:agrhi/core/utils/routes.dart';

abstract final class AppRoutes {
  static final Map<String, WidgetBuilder> builders = {
    Routes.splash: (context) => const SplashScreen(),
    Routes.login: (context) => const LoginScreen(),
    Routes.signup: (context) => const SignupScreen(),
    Routes.dashboard: (context) {
      final photo = ModalRoute.of(context)?.settings.arguments;
      return DashboardScreen(
        profileRefresh: photo is Future<void> ? photo : null,
      );
    },
    Routes.modelManager: (context) => const ModelManagerScreen(),
    Routes.cropCare: (context) => const CropCareScreen(),
  };
}
