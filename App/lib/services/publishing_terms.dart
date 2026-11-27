import 'dart:async';

import 'package:agrhi/services/session_coordinator.dart';

class PublishingPolicy {
  const PublishingPolicy(this.id, this.version, this.terms, this.guidelines);

  final String id;
  final String version;
  final Uri terms;
  final Uri guidelines;

  static PublishingPolicy? parse(Object? value) {
    if (value is! Map || value['policyId'] != 'ugc_terms') return null;
    final version = value['version'];
    final terms = _https(value['termsUrl']);
    final guidelines = _https(value['guidelinesUrl']);
    if (version is! String ||
        version.isEmpty ||
        terms == null ||
        guidelines == null) {
      return null;
    }
    return PublishingPolicy('ugc_terms', version, terms, guidelines);
  }

  static Uri? _https(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? uri
        : null;
  }

  Map<String, dynamic> get acceptance => {
    'policyId': id,
    'version': version,
    'accepted': true,
  };
}

// A prompt belongs only to the foreground action that supplied it.
// Background requests and older clients still receive the server rejection.
abstract final class PublishingTerms {
  static final _key = Object();

  static Future<T> withPrompt<T>(
    Future<T> Function() action,
    Future<bool> Function(PublishingPolicy) prompt,
  ) {
    final flow = _TermsFlow(SessionCoordinator.instance.generation, prompt);
    return runZoned(action, zoneValues: {_key: flow});
  }

  static Future<bool> retryAfterAcceptance(
    int? statusCode,
    Object? body,
  ) async {
    final flow = Zone.current[_key] as _TermsFlow?;
    if (flow == null ||
        !flow.isCurrent ||
        statusCode != 428 ||
        body is! Map ||
        body['code'] != 'TERMS_ACCEPTANCE_REQUIRED') {
      return false;
    }
    final policy = PublishingPolicy.parse(body['policy']);
    if (policy == null) return false;
    return await flow.prompt(policy) && flow.isCurrent;
  }
}

class _TermsFlow {
  const _TermsFlow(this.generation, this.prompt);

  final int generation;
  final Future<bool> Function(PublishingPolicy) prompt;

  bool get isCurrent =>
      SessionCoordinator.instance.generation == generation &&
      !SessionCoordinator.instance.isClosing;
}
