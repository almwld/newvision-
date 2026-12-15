import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../platform/eye_control_platform.dart';
import '../../services/gaze_fusion_service.dart';

class CalibrationPage extends StatefulWidget {
  const CalibrationPage({super.key, EyeControlPlatform? platform}) : _platform = platform;
  final EyeControlPlatform? _platform;

  @override
  State<CalibrationPage> createState() => _CalibrationPageState();
}

class _CalibrationPageState extends State<CalibrationPage> {
  late final EyeControlPlatform _platform = widget._platform ?? EyeControlPlatform();

  // Match Mudabbir's nine-point gaze calibration geometry.
  static const targets = <Offset>[
    Offset(0.15, 0.22), Offset(0.50, 0.22), Offset(0.85, 0.22),
    Offset(0.15, 0.50), Offset(0.50, 0.50), Offset(0.85, 0.50),
    Offset(0.15, 0.78), Offset(0.50, 0.78), Offset(0.85, 0.78),
  ];

  int _index = -1;
  bool _running = false;
  bool _saving = false;
  String? _error;
  Timer? _timer;
  final List<Map<String, double>> _samples = [];
  final List<Map<String, double>> _current = [];
  final List<Map<String, double>> _currentAngles = [];
  bool _reading = false;
  bool _cameraReady = false;
  bool _cameraStarting = false;

  @override
  void initState() {
    super.initState();
    // The nine targets must cover the same coordinate space used by Android
    // Accessibility gestures and the system-wide gaze cursor.
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    // Start the front-camera preview as soon as calibration opens, not only
    // after the user presses the calibration button.
    unawaited(_ensureCameraPreview());
  }


  Future<void> _ensureCameraPreview() async {
    if (_cameraReady || _cameraStarting) return;
    if (mounted) setState(() { _cameraStarting = true; _error = null; });
    try {
      await _platform.startCamera(forCalibration: true);
      if (!mounted) return;
      setState(() { _cameraReady = true; _cameraStarting = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _cameraStarting = false;
        _cameraReady = false;
        _error = 'تعذر تشغيل الكاميرا الأمامية. تحقق من إذن الكاميرا ثم أعد المحاولة. $error';
      });
    }
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _samples.clear();
      _index = 0;
      _running = true;
    });

    try {
      if (!_cameraReady) {
        await _ensureCameraPreview();
        if (!_cameraReady) throw StateError('الكاميرا غير جاهزة. اسمح باستخدام الكاميرا ثم أعد المحاولة.');
      }
      await _captureTarget();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _index = -1;
        _error = error.toString();
      });
    }
  }

  Future<void> _captureTarget() async {
    if (!_running || _index < 0 || _index >= targets.length) return;
    _current.clear();
    _currentAngles.clear();
    var ticks = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 50), (timer) async {
      if (_reading) return;
      _reading = true;
      ticks++;
      try {
        final gaze = await _platform.latestGaze();
        if (gaze != null && gaze['confidence'] is num && gaze['blinking'] != true) {
          final confidence = (gaze['confidence'] as num).toDouble();
          if (confidence >= 0.35 &&
              gaze['leftIrisX'] is num &&
              gaze['leftIrisY'] is num &&
              gaze['rightIrisX'] is num &&
              gaze['rightIrisY'] is num) {
            _current.add({
              'leftIrisX': (gaze['leftIrisX'] as num).toDouble(),
              'leftIrisY': (gaze['leftIrisY'] as num).toDouble(),
              'rightIrisX': (gaze['rightIrisX'] as num).toDouble(),
              'rightIrisY': (gaze['rightIrisY'] as num).toDouble(),
            });
            final yaw = gaze['yawDegrees'];
            final pitch = gaze['pitchDegrees'];
            if (yaw is num && pitch is num &&
                yaw.toDouble().isFinite && pitch.toDouble().isFinite) {
              _currentAngles.add({
                'yawDegrees': yaw.toDouble(),
                'pitchDegrees': pitch.toDouble(),
              });
            }
          }
        }
      } catch (error) {
        _error = 'تعذر قراءة بيانات النظر أثناء المعايرة: $error';
      } finally {
        _reading = false;
      }

      if (ticks >= 20) {
        timer.cancel();
        final point = targets[_index];
        if (_current.length >= 8) {
          _error = null;
          double average(String key) =>
              _current.map((item) => item[key]!).reduce((a, b) => a + b) / _current.length;
          final sample = <String, double>{
            'leftIrisX': average('leftIrisX'),
            'leftIrisY': average('leftIrisY'),
            'rightIrisX': average('rightIrisX'),
            'rightIrisY': average('rightIrisY'),
            'targetX': point.dx,
            'targetY': point.dy,
          };
          // Prefer the same L2CS yaw/pitch calibration path used by the
          // native inference pipeline when every target has enough stable
          // angle samples; otherwise use the iris-feature calibration path.
          if (_currentAngles.length >= 8) {
            double averageAngle(String key) => _currentAngles
                .map((item) => item[key]!)
                .reduce((a, b) => a + b) / _currentAngles.length;
            sample['yawDegrees'] = averageAngle('yawDegrees');
            sample['pitchDegrees'] = averageAngle('pitchDegrees');
          }
          _samples.add(sample);
        } else {
          _error = 'لم يتم التقاط نظر ثابت. حاول مرة أخرى.';
          _running = false;
          _index = -1;
          await _platform.stopCamera();
          if (!mounted) return;
          setState(() {});
          return;
        }

        if (!mounted) return;
        if (_samples.length == targets.length) {
          setState(() => _saving = true);
          try {
            await _platform.fitCalibration(_samples);
            final hasCompleteAngles = _samples.length == targets.length &&
                _samples.every((sample) =>
                    sample['yawDegrees']?.isFinite == true &&
                    sample['pitchDegrees']?.isFinite == true);
            if (hasCompleteAngles) {
              final fusion = GazeFusionService.instance;
              await fusion.load();
              await fusion.fit(
                samples: _samples.map((sample) => GazeCalibrationSample(
                  yawDegrees: sample['yawDegrees']!,
                  pitchDegrees: sample['pitchDegrees']!,
                  targetX: sample['targetX']!,
                  targetY: sample['targetY']!,
                )).toList(growable: false),
              );
            } else {
              throw StateError(
                'لم تصل زوايا النظر التسع كاملة؛ لم يتم تفعيل معايرة GazeFusion.',
              );
            }
            await _platform.stopCamera();
            if (mounted) {
              setState(() {
                _saving = false;
                _running = false;
                _index = -1;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم حفظ المعايرة بنجاح.')),
              );
            }
          } catch (error) {
            if (mounted) {
              setState(() {
                _saving = false;
                _running = false;
                _error = error.toString();
              });
            }
          }
          return;
        }

        if (mounted) {
          setState(() => _index++);
          await _captureTarget();
        }
      }
    });
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_cameraReady || _running) {
      unawaited(_platform.stopCamera());
    }
    unawaited(SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    ));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _index >= 0 && _index < targets.length;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: AndroidView(viewType: 'com.eyecontrol/camera_preview'),
          ),
          const Positioned.fill(
            child: ColoredBox(color: Color(0x660A1720)),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(
                    _running ? 'انظر إلى النقطة دون تحريك الرأس' : 'عاير النظام للحصول على دقة أعلى',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _cameraReady ? 'الكاميرا الأمامية تعمل — ضع وجهك داخل الإطار' : (_cameraStarting ? 'جارٍ تشغيل الكاميرا الأمامية…' : 'معاينة الكاميرا الأمامية بانتظار الإذن'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _cameraReady ? Colors.lightGreenAccent : Colors.white),
                  ),
                  const SizedBox(height: 8),
                  const Text('سيتم التقاط 9 نقاط ومعالجة البيانات محلياً.', textAlign: TextAlign.center),
                  const Spacer(),
                  if (!_running)
                    FilledButton.icon(
                      onPressed: (_saving || _cameraStarting) ? null : _start,
                      icon: const Icon(Icons.tune),
                      label: const Text('بدء المعايرة'),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const Spacer(),
                ],
              ),
            ),
          ),
          if (active)
            Align(
              alignment: Alignment(targets[_index].dx * 2 - 1, targets[_index].dy * 2 - 1),
              child: const _CalibrationDot(),
            ),
          if (_saving)
            const ColoredBox(
              color: Color(0x66000000),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

class _CalibrationDot extends StatelessWidget {
  const _CalibrationDot();

  @override
  Widget build(BuildContext context) => Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Theme.of(context).colorScheme.primary,
          boxShadow: [
            BoxShadow(
              blurRadius: 18,
              spreadRadius: 4,
              color: Theme.of(context).colorScheme.primary.withOpacity(0.35),
            ),
          ],
        ),
        child: const Center(
          child: CircleAvatar(radius: 6, backgroundColor: Colors.white),
        ),
      );
}
