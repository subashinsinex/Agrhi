import 'dart:async';
import 'package:flutter/foundation.dart';

/// Keeps account cleanup exclusive with operations that can commit user data.
/// Nested operations are allowed to finish while logout drains their parent.
class SessionCoordinator {
  static final instance = SessionCoordinator();
  final Object _zoneKey = Object();
  int _active = 0;
  bool _closing = false;
  final _accountChanges = ValueNotifier<int>(0);
  final accountRemoval = ValueNotifier<int?>(null);
  Completer<void>? _idle;
  bool get isClosing => _closing;
  int get generation => _accountChanges.value;
  ValueListenable<int> get accountChanges => _accountChanges;

  void signalAccountRemoval(int expectedGeneration) {
    if (generation == expectedGeneration) {
      accountRemoval.value = expectedGeneration;
    }
  }

  Future<T> run<T>(Future<T> Function() action) async {
    final parent = Zone.current[_zoneKey] as _SessionOperation?;
    if ((_closing && parent?.active != true) ||
        (parent != null && parent.generation != generation)) {
      throw StateError('Session is no longer available');
    }
    final operation = _SessionOperation(generation);
    _active++;
    try {
      return await runZoned(action, zoneValues: {_zoneKey: operation});
    } finally {
      operation.active = false;
      if (--_active == 0) {
        _idle?.complete();
        _idle = null;
      }
    }
  }

  Future<void> beginClose() async {
    if (_closing) throw StateError('Logout already in progress');
    _closing = true;
    if (_active > 0) {
      _idle ??= Completer<void>();
      await _idle!.future;
    }
  }

  void reopen() => _closing = false;

  void invalidateAccount() => _accountChanges.value++;
}

class _SessionOperation {
  _SessionOperation(this.generation);

  final int generation;
  bool active = true;
}
