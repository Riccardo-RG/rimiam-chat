import 'dart:async';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'ui_language.dart';

/// Local privacy gate above the whole Navigator, including dialogs and the
/// routes reached from notifications. Login and server permissions are separate.
class SessionShield extends StatefulWidget {
  const SessionShield({
    super.key,
    required this.child,
    required this.clearPending,
    this.authenticator,
  });

  final Widget child;
  final Future<void> Function() clearPending;
  final LocalAuthentication? authenticator;

  static SessionShieldState of(BuildContext context) =>
      context.findAncestorStateOfType<SessionShieldState>()!;

  @override
  SessionShieldState createState() => SessionShieldState();
}

class SessionShieldState extends State<SessionShield>
    with WidgetsBindingObserver {
  late final _auth = widget.authenticator ?? LocalAuthentication();
  RimiamApi? _api;
  Completer<bool>? _ready;
  bool _locked = false, _obscure = false, _busy = false;
  bool _disconnecting = false, _resetting = false;
  bool _saving = false;
  int _epoch = 0;
  String? _error;

  // OS previews are created outside Flutter. Older hosts lack the optional
  // channel; that must not turn off the Dart gate over the navigation stack.
  Future<void> _protectPreview(bool enabled) async {
    try {
      await const MethodChannel('rimiam/app_privacy')
          .invokeMethod<void>('protectPreview', enabled);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The server has validated the token. On cold start, do not mount Home
  /// (including account-scoped imports and drafts) until the OS confirms.
  Future<bool> bind(RimiamApi api) async {
    if (identical(_api, api)) return _ready?.future ?? true;
    if (_api != null || api.actorId.isEmpty)
      throw StateError('Sessione non valida.');
    _api = api;
    unawaited(_protectPreview(api.biometricLock));
    if (!api.biometricLock) return true;
    _ready = Completer<bool>();
    _lock();
    return _ready!.future;
  }

  void detach(RimiamApi api) {
    if (!identical(_api, api)) return;
    _epoch++;
    _api = null;
    unawaited(_protectPreview(false));
    _ready?.complete(false);
    _ready = null;
    setState(() {
      _locked = _obscure = _disconnecting = _busy = false;
      _error = null;
    });
  }

  void _lock() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _locked = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_api == null) return;
    final background =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (background) {
      // A late biometric callback for a previous foreground period must
      // never unlock a subsequent one, including during preference changes.
      _epoch++;
      if (_api!.biometricLock || _saving) _lock();
    }
    // A biometric prompt may briefly cause inactive. Hide the preview, but
    // require another challenge only after actually leaving the foreground.
    final obscure = state != AppLifecycleState.resumed && _api!.biometricLock;
    if (_obscure != obscure) setState(() => _obscure = obscure);
  }

  Future<String?> _verify(String reason) async {
    try {
      final success = await _auth.authenticate(
        localizedReason: uiText(context, reason),
        biometricOnly: true,
      );
      return success ? null : 'Verifica non completata. Riprova.';
    } on LocalAuthException catch (error) {
      return switch (error.code) {
        LocalAuthExceptionCode.noBiometricHardware =>
          'Questo dispositivo non supporta la biometria.',
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled =>
          'Configura la biometria nelle impostazioni del dispositivo.',
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout =>
          'Biometria bloccata. Sblocca il dispositivo e riprova.',
        _ => 'Verifica non completata. Riprova.',
      };
    } on Object {
      return 'Biometria non disponibile. Riprova.';
    }
  }

  Future<String?> change(RimiamApi api, bool enable) async {
    const interrupted = 'Modifica interrotta. Riprova.';
    if (!identical(_api, api) || _busy || _locked || _disconnecting)
      return interrupted;
    final epoch = _epoch;
    _busy = true;
    try {
      final issue = await _verify(
        enable
            ? 'Attiva il blocco biometrico di RIMIAM.'
            : 'Disattiva il blocco biometrico di RIMIAM.',
      );
      if (!mounted || epoch != _epoch || !identical(api, _api))
        return interrupted;
      if (issue != null) return issue;
      _saving = true;
      await api.setBiometricLock(enable);
      if (mounted && identical(api, _api)) unawaited(_protectPreview(enable));
      return null;
    } on Object {
      return 'Impossibile salvare il blocco biometrico. Riprova.';
    } finally {
      _saving = false;
      if (mounted && identical(api, _api)) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _unlock() async {
    if (_busy || _disconnecting || !_locked) return;
    final epoch = _epoch;
    setState(() {
      _error = null;
      _busy = true;
    });
    final issue = await _verify('Sblocca RIMIAM su questo dispositivo.');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (_epoch != epoch || _api == null) return;
      _error = issue;
      if (issue != null) return;
      _locked = false;
      _ready?.complete(true);
      _ready = null;
    });
  }

  Future<void> _logout() async {
    final api = _api;
    if (api == null || _busy || !_locked) return;
    setState(() {
      _busy = _disconnecting = true;
      _error = null;
    });
    try {
      await widget.clearPending();
      await api.logout();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Uscita non completata. Controlla la connessione e riprova.';
        });
      }
      return;
    }
    if (!mounted) return;
    // Unmount every protected route before exposing the login screen, even
    // if logout was requested with a nested editor or modal open.
    setState(() => _resetting = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    detach(api);
    setState(() => _resetting = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _epoch++;
    _ready?.complete(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hide = _locked || _obscure;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_resetting)
          Offstage(
            offstage: hide,
            child: ExcludeFocus(
              excluding: hide,
              child: TickerMode(enabled: !hide, child: widget.child),
            ),
          ),
        if (hide)
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/brand.png',
                          width: 62,
                          height: 62,
                          excludeFromSemantics: true,
                        ),
                        if (!_obscure && !_resetting) ...[
                          const SizedBox(height: 20),
                          Semantics(
                            header: true,
                            child: Text(
                              uiText(context, 'RIMIAM è bloccata'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_error != null)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                uiText(context, _error!),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          const SizedBox(height: 16),
                          if (!_disconnecting)
                            FilledButton.icon(
                              onPressed: _busy ? null : _unlock,
                              icon: const Icon(Icons.fingerprint),
                              label: Text(uiText(context, 'Sblocca')),
                            ),
                          TextButton(
                            onPressed: _busy ? null : _logout,
                            child: Text(
                              uiText(
                                context,
                                _disconnecting
                                    ? (_busy ? 'Uscita in corso' : 'Riprova')
                                    : 'Esci e accedi di nuovo',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class SessionLockSetting extends StatefulWidget {
  const SessionLockSetting({super.key, required this.api});
  final RimiamApi api;

  @override
  State<SessionLockSetting> createState() => _SessionLockSettingState();
}

class _SessionLockSettingState extends State<SessionLockSetting> {
  bool _busy = false;
  String? _issue;

  Future<void> _change(bool enabled) async {
    if (_busy) return;
    setState(() {
      _issue = null;
      _busy = true;
    });
    final issue = await SessionShield.of(context).change(widget.api, enabled);
    if (mounted) {
      setState(() {
        _issue = issue;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    secondary: const Icon(Icons.fingerprint),
    title: Text(uiText(context, 'Blocco biometrico')),
    subtitle: Semantics(
      liveRegion: _issue != null,
      child: Text(
        uiText(
          context,
          _issue ?? 'Sblocca questa sessione quando riapri l’app o torni da un’altra app.',
        ),
      ),
    ),
    value: widget.api.biometricLock,
    onChanged: _busy ? null : _change,
  );
}
