import 'package:agrhi/services/notification_service.dart';
import 'package:agrhi/views/shared/custom_app_bar.dart';
import 'package:agrhi/views/shared/smart_retranslator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool? _enabled;
  bool? _canAlert;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _run(_readSettings);
  }

  Future<void> _readSettings() async {
    final enabled = await NotificationService.getAppTipsEnabled();
    final canAlert = await NotificationService.appTipsCanAlert();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _canAlert = canAlert;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Could not update notifications. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppBar(title: 'Notifications', showOnlineStatus: false),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                if (_enabled case final enabled?)
                  SwitchListTile(
                    title: const SmartReTranslator(text: 'AGRHI app tips'),
                    subtitle: const SmartReTranslator(
                      text: 'Occasional daytime tips about using the app.',
                    ),
                    secondary: const Icon(Icons.tips_and_updates_outlined),
                    value: enabled,
                    onChanged: _busy
                        ? null
                        : (value) => _run(() async {
                            await NotificationService.setAppTipsEnabled(value);
                            await _readSettings();
                          }),
                  ),
                if (_canAlert == false)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: SmartReTranslator(
                      text:
                          'Allow AGRHI app tip banners in your device notification settings.',
                    ),
                  ),
                if (!kReleaseMode) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            final sent =
                                await NotificationService.sendTestAppTip();
                            await _readSettings();
                            if (mounted && sent) {
                              setState(
                                () => _message = 'Test notification sent.',
                              );
                            }
                          }),
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const SmartReTranslator(
                      text: 'Send test notification',
                    ),
                  ),
                ],
                if (_message case final message?)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: SmartReTranslator(text: message),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
