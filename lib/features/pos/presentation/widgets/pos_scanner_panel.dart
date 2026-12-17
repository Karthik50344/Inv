import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:inventrix/app/theme/app_spacing.dart';
import 'package:inventrix/features/pos/domain/services/scan_code_resolver.dart';
import 'package:inventrix/shared/presentation/widgets/app_widgets.dart';
import 'package:inventrix/shared/presentation/widgets/barcode_wedge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The camera, the torch and pause buttons and the manual code field.
///
/// The camera is only running while this panel is visible and wanted:
/// * it stops when the app goes to the background and restarts on return;
/// * it stops when the panel is disposed (leaving the POS screen);
/// * the POS page stops it while another screen or sheet is on top, using
///   [PosScannerPanelState.pauseCamera] / [PosScannerPanelState.resumeCamera];
/// * [paused] (the pause button) stops it until resumed.
///
/// A device without a camera, or a refused camera permission, shows a clear
/// message and the manual field keeps working (it also accepts keyboard-style
/// barcode scanners, which "type" the code and press Enter).
class PosScannerPanel extends StatefulWidget {
  /// Creates the panel.
  const PosScannerPanel({
    required this.onCode,
    required this.onManualCode,
    required this.paused,
    required this.onPausedChanged,
    this.autoStart = true,
    this.height = 220,
    this.autofocusManual = false,
    super.key,
  });

  /// A code read by the camera.
  final void Function(String raw, ScanFormat format) onCode;

  /// A code typed or sent by a keyboard scanner.
  final ValueChanged<String> onManualCode;

  /// Whether scanning is paused.
  final bool paused;

  /// The pause button was pressed.
  final ValueChanged<bool> onPausedChanged;

  /// Whether the camera starts when the panel appears.
  final bool autoStart;

  /// Height of the camera view.
  final double height;

  /// Whether the manual field takes the keyboard focus at once (tablets with
  /// a hardware scanner).
  final bool autofocusManual;

  @override
  State<PosScannerPanel> createState() => PosScannerPanelState();
}

/// State of [PosScannerPanel]; the POS page uses its camera controls.
class PosScannerPanelState extends State<PosScannerPanel>
    with WidgetsBindingObserver {
  static const List<BarcodeFormat> _formats = [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.code93,
    BarcodeFormat.itf,
    BarcodeFormat.qrCode,
  ];

  late final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
    formats: _formats,
  );
  final TextEditingController _manual = TextEditingController();
  final FocusNode _manualFocus = FocusNode();

  bool _wanted = false;
  bool _suspended = false;
  bool _starting = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wanted = widget.autoStart && !widget.paused;
    if (_wanted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  @override
  void didUpdateWidget(PosScannerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paused != widget.paused) {
      if (widget.paused) {
        _stop();
      } else if (_wanted) {
        _start();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_wanted && !widget.paused && !_suspended) {
        _start();
      }
    } else {
      _stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _manual.dispose();
    _manualFocus.dispose();
    super.dispose();
  }

  /// Stops the camera while another screen is on top of the POS screen.
  Future<void> pauseCamera() async {
    _suspended = true;
    await _stop();
  }

  /// Starts the camera again after [pauseCamera].
  Future<void> resumeCamera() async {
    _suspended = false;
    if (_wanted && !widget.paused && mounted) {
      await _start();
    }
  }

  Future<void> _start() async {
    // mobile_scanner has no Windows implementation.
    if (defaultTargetPlatform == TargetPlatform.windows) return;
    if (_starting || !mounted || _suspended) {
      return;
    }
    _starting = true;
    try {
      await _controller.start();
      if (mounted) {
        setState(() => _problem = null);
      }
    } on MobileScannerException catch (error) {
      if (mounted) {
        setState(() => _problem = _describe(error));
      }
    } on Object {
      if (mounted) {
        setState(() => _problem = 'The camera could not be started.');
      }
    } finally {
      _starting = false;
    }
  }

  Future<void> _stop() async {
    try {
      await _controller.stop();
    } on Object {
      // The camera was not running.
    }
  }

  String _describe(MobileScannerException error) {
    switch (error.errorCode) {
      case MobileScannerErrorCode.permissionDenied:
        return 'Camera access is turned off. Allow the camera for this app in '
            'the phone settings, then try again. You can still type or scan '
            'codes with a barcode scanner below.';
      case MobileScannerErrorCode.unsupported:
        return 'This device has no usable camera. Type the code below, or use '
            'a barcode scanner.';
      default:
        return 'The camera could not be started. Try again.';
    }
  }

  ScanFormat _format(BarcodeFormat format) => switch (format) {
    BarcodeFormat.qrCode => ScanFormat.qr,
    BarcodeFormat.ean13 => ScanFormat.ean13,
    BarcodeFormat.ean8 => ScanFormat.ean8,
    BarcodeFormat.upcA => ScanFormat.upcA,
    BarcodeFormat.upcE => ScanFormat.upcE,
    BarcodeFormat.code128 => ScanFormat.code128,
    _ => ScanFormat.otherBarcode,
  };

  void _onDetect(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null && raw.trim().isNotEmpty) {
        widget.onCode(raw, _format(barcode.format));
        return;
      }
    }
  }

  void _submitManual(String value) {
    final code = value.trim();
    if (code.isEmpty) {
      return;
    }
    widget.onManualCode(code);
    _manual.clear();
    _manualFocus.requestFocus();
  }

  Future<void> _toggleCamera() async {
    if (_wanted) {
      setState(() => _wanted = false);
      await _stop();
    } else {
      setState(() => _wanted = true);
      widget.onPausedChanged(false);
      await _start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cameraOn = _wanted && _problem == null && !widget.paused;
    final panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (defaultTargetPlatform != TargetPlatform.windows) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: widget.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (cameraOn && !_suspended)
                    MobileScanner(
                      controller: _controller,
                      onDetect: _onDetect,
                      fit: BoxFit.cover,
                    )
                  else
                    _Placeholder(
                      problem: _problem,
                      paused: widget.paused,
                      suspended: _suspended,
                      onStart: _toggleCamera,
                    ),
                  if (cameraOn && !_suspended) ...[
                    const _AimFrame(),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Row(
                        children: [
                          _TorchButton(controller: _controller),
                          AppSpacing.hGap8,
                          _RoundButton(
                            key: const Key('pos_pause_scanner'),
                            icon: Icons.pause,
                            tooltip: 'Pause scanning',
                            onPressed: () => widget.onPausedChanged(true),
                          ),
                          AppSpacing.hGap8,
                          _RoundButton(
                            key: const Key('pos_close_camera'),
                            icon: Icons.videocam_off_outlined,
                            tooltip: 'Turn the camera off',
                            onPressed: _toggleCamera,
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (widget.paused && _wanted)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: _RoundButton(
                        key: const Key('pos_resume_scanner'),
                        icon: Icons.play_arrow,
                        tooltip: 'Resume scanning',
                        onPressed: () => widget.onPausedChanged(false),
                      ),
                    ),
                ],
              ),
            ),
          ),
          AppSpacing.gap8,
        ],
        AppTextField(
          key: const Key('pos_code_field'),
          controller: _manual,
          focusNode: _manualFocus,
          autofocus:
              widget.autofocusManual ||
              defaultTargetPlatform == TargetPlatform.windows,
          hint: 'Scan or type barcode / SKU',
          prefixIcon: Icons.qr_code_scanner,
          textInputAction: TextInputAction.done,
          onSubmitted: _submitManual,
          suffix: IconButton(
            key: const Key('pos_code_submit'),
            tooltip: 'Add',
            icon: Icon(Icons.keyboard_return, color: theme.colorScheme.primary),
            onPressed: () => _submitManual(_manual.text),
          ),
        ),
      ],
    );
    if (defaultTargetPlatform != TargetPlatform.windows) return panel;
    return BarcodeWedge(onCode: widget.onManualCode, child: panel);
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.problem,
    required this.paused,
    required this.suspended,
    required this.onStart,
  });

  final String? problem;
  final bool paused;
  final bool suspended;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String text;
    if (problem != null) {
      text = problem!;
    } else if (paused) {
      text = 'Scanning is paused.';
    } else if (suspended) {
      text = 'The camera is off while another screen is open.';
    } else {
      text = 'The camera is off.';
    }
    return ColoredBox(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              problem != null
                  ? Icons.no_photography_outlined
                  : Icons.videocam_off_outlined,
              size: 32,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            AppSpacing.gap8,
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (!suspended) ...[
              AppSpacing.gap12,
              AppButton(
                key: const Key('pos_start_camera'),
                label: problem != null ? 'Try again' : 'Start camera',
                icon: Icons.photo_camera_outlined,
                size: AppButtonSize.small,
                onPressed: onStart,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AimFrame extends StatelessWidget {
  const _AimFrame();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: FractionallySizedBox(
        widthFactor: 0.7,
        heightFactor: 0.55,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white70, width: 2),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black54,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: tooltip,
      icon: Icon(icon, color: Colors.white),
      onPressed: onPressed,
    ),
  );
}

class _TorchButton extends StatelessWidget {
  const _TorchButton({required this.controller});

  final MobileScannerController controller;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<MobileScannerState>(
        valueListenable: controller,
        builder: (context, value, _) {
          if (value.torchState == TorchState.unavailable) {
            return const SizedBox.shrink();
          }
          final on = value.torchState == TorchState.on;
          return _RoundButton(
            key: const Key('pos_torch'),
            icon: on ? Icons.flash_on : Icons.flash_off,
            tooltip: on ? 'Turn the torch off' : 'Turn the torch on',
            onPressed: controller.toggleTorch,
          );
        },
      );
}
