import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/lone_config.dart';
import '../../core/theme.dart';
import '../../models/camera_registry.dart';
import '../../router/app_router.dart';
import '../../services/camera_service.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../services/shutter_sound_service.dart';
import '../../widgets/lone_wordmark.dart';
import 'camera_notifier.dart';
import 'capture_pipeline.dart';
import 'lone_watermark_renderer.dart';

/// lone 极简主拍摄界面（与 lone-camera.html 预览 1:1 对齐）
/// 底层完整复用原生 CameraX/AVFoundation 预览与 CapturePipeline + LoneWatermarkRenderer 导出。
class LoneCameraScreen extends ConsumerStatefulWidget {
  final String? initialCameraId;

  const LoneCameraScreen({super.key, this.initialCameraId});

  @override
  ConsumerState<LoneCameraScreen> createState() => _LoneCameraScreenState();
}

class _LoneCameraScreenState extends ConsumerState<LoneCameraScreen>
    with WidgetsBindingObserver {
  String _selectedCategory = 'film';
  bool _showFlash = false;
  int _countdown = 0;
  Timer? _countdownTimer;
  bool _importing = false;
  bool _resuming = false;
  bool _deckOpen = false;
  String _paperStyle = 'white';

  static const _ratioOrderByCategory = <String, List<String>>{
    'film': ['ratio_3_2', 'ratio_4_3', 'ratio_1_1', 'ratio_16_9'],
    'ccd': ['ratio_4_3', 'ratio_3_2', 'ratio_1_1', 'ratio_16_9'],
    'instant': ['ratio_1_1', 'ratio_3_4', 'ratio_4_3'],
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    final camNotifier = ref.read(cameraAppProvider.notifier);
    await camNotifier.initialize(
      initialCameraId: widget.initialCameraId ?? 'lone_portra',
    );
    if (!mounted) return;
    final activeId = ref.read(cameraAppProvider).activeCameraId;
    final entry = kAllCameras.where((c) => c.id == activeId).firstOrNull;
    if (entry != null) {
      setState(() => _selectedCategory = entry.category);
    }
    await _ensurePermissionAndInitPreview();
  }

  Future<void> _ensurePermissionAndInitPreview() async {
    if (!mounted) return;
    final status = await Permission.camera.request();
    if (!status.isGranted || !mounted) return;
    final state = ref.read(cameraAppProvider);
    final svc = ref.read(cameraServiceProvider.notifier);
    await svc.initCamera(resolution: state.previewResolutionTag);
    if (!mounted) return;
    await ref
        .read(cameraAppProvider.notifier)
        .resyncLifecycleTransaction(reason: 'loneScreenInit');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _resumePreview();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      ref.read(cameraServiceProvider.notifier).stopPreview();
    }
  }

  Future<void> _resumePreview() async {
    if (!mounted || _resuming) return;
    _resuming = true;
    final camState = ref.read(cameraAppProvider);
    final svc = ref.read(cameraServiceProvider.notifier);
    try {
      // 借鉴 CamerAwesome 状态机：切回页面先解绑旧 Surface，再短暂等待后重新初始化，避免黑屏
      await svc
          .stopPreview()
          .timeout(const Duration(milliseconds: 800), onTimeout: () {});
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;
      await svc
          .initCamera(resolution: camState.previewResolutionTag)
          .timeout(const Duration(seconds: 3), onTimeout: () {});
      if (!mounted) return;
      await ref
          .read(cameraAppProvider.notifier)
          .resyncLifecycleTransaction(reason: 'loneResume');
    } catch (_) {} finally {
      _resuming = false;
    }
  }

  double _ratioAspect(String? ratioId, String category) {
    switch (ratioId) {
      case 'ratio_3_2':
        return 3 / 2;
      case 'ratio_4_3':
        return 4 / 3;
      case 'ratio_1_1':
        return 1.0;
      case 'ratio_16_9':
        return 16 / 9;
      case 'ratio_3_4':
        return 3 / 4;
      default:
        return category == 'instant'
            ? 1.0
            : category == 'ccd'
                ? 4 / 3
                : 3 / 2;
    }
  }

  String _ratioLabel(String? ratioId, String category) {
    switch (ratioId) {
      case 'ratio_3_2':
        return '3:2';
      case 'ratio_4_3':
        return '4:3';
      case 'ratio_1_1':
        return '1:1';
      case 'ratio_16_9':
        return '16:9';
      case 'ratio_3_4':
        return '3:4';
      default:
        return category == 'instant'
            ? '1:1'
            : category == 'ccd'
                ? '4:3'
                : '3:2';
    }
  }

  String _qualityLabel(int level) => switch (level) {
        0 => '标清',
        1 => '清晰',
        _ => '高清',
      };

  String _soundLabel(String category, bool enabled) {
    if (!enabled) return '静音';
    return switch (category) {
      'ccd' => '电子音',
      'instant' => '吐纸声',
      _ => '机械声',
    };
  }

  Future<void> _cycleRatio(CameraAppState st) async {
    HapticFeedback.selectionClick();
    final entry = kAllCameras.where((c) => c.id == st.activeCameraId).firstOrNull;
    final category = entry?.category ?? _selectedCategory;
    final list = _ratioOrderByCategory[category] ?? ['ratio_3_2', 'ratio_4_3'];
    final idx = list.indexOf(st.activeRatioId ?? list.first);
    final next = list[(idx + 1) % list.length];
    await ref.read(cameraAppProvider.notifier).selectRatioAndSync(next);
  }

  void _toggleWatermark(CameraAppState st) {
    HapticFeedback.selectionClick();
    final notifier = ref.read(cameraAppProvider.notifier);
    final wmOn = (st.activeWatermarkId ?? '').isNotEmpty &&
        st.activeWatermarkId != 'none';
    if (wmOn) {
      notifier.selectWatermark('none');
    } else {
      final presetId = st.camera?.defaultSelection.watermarkPresetId ?? 'date_amber';
      notifier.selectWatermark(presetId == 'none' ? 'date_amber' : presetId);
    }
  }

  Future<void> _onShutterPressed(CameraAppState st) async {
    if (st.isTakingPhoto || _countdown > 0) return;
    if (st.timerSeconds > 0) {
      setState(() => _countdown = st.timerSeconds);
      _countdownTimer?.cancel();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (_countdown <= 1) {
          t.cancel();
          setState(() => _countdown = 0);
          _captureNow(st);
        } else {
          setState(() => _countdown--);
        }
      });
      return;
    }
    await _captureNow(st);
  }

  Future<void> _captureNow(CameraAppState st) async {
    HapticFeedback.mediumImpact();
    if (st.shutterSoundEnabled) {
      unawaited(ShutterSoundService.instance.play(st.activeCameraId));
    }
    setState(() => _showFlash = true);
    Future.delayed(const Duration(milliseconds: 110), () {
      if (mounted) setState(() => _showFlash = false);
    });

    final result = await ref.read(cameraAppProvider.notifier).takePhoto();
    if (!mounted) return;
    if (result != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            '已保存至相册',
            style: TextStyle(color: AppTheme.primaryColor, fontSize: 12),
          ),
          backgroundColor: AppTheme.surfaceColor,
          duration: const Duration(milliseconds: 1100),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: const BorderSide(color: AppTheme.hairlineColor, width: 0.6),
          ),
        ),
      );
    }
  }

  Future<void> _importAndDevelop(CameraAppState st) async {
    if (_importing || st.camera == null) return;
    setState(() => _importing = true);
    try {
      final picker = ImagePicker();
      final file = await picker.pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final wmOn = (st.activeWatermarkId ?? '').isNotEmpty &&
          st.activeWatermarkId != 'none';
      final pipeline = CapturePipeline(camera: st.camera!);
      final res = await pipeline.process(
        imagePath: file.path,
        selectedRatioId: st.activeRatioId ?? 'ratio_3_2',
        selectedFrameId: 'none',
        selectedWatermarkId: wmOn ? (st.activeWatermarkId ?? 'date_amber') : 'none',
        maxDimension: CapturePipeline.kMaxDimHigh,
        jpegQuality: CapturePipeline.kJpegQualityHigh,
      );
      if (res != null) {
        await PhotoManager.editor.saveImage(res.bytes, filename: 'lone_${DateTime.now().millisecondsSinceEpoch}.jpg');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已导入并处理保存至相册'),
            duration: Duration(milliseconds: 1400),
          ),
        );
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _selectCategory(String category) {
    HapticFeedback.selectionClick();
    setState(() => _selectedCategory = category);
    final list = camerasByCategory(category);
    if (list.isNotEmpty) {
      final activeId = ref.read(cameraAppProvider).activeCameraId;
      if (!list.any((c) => c.id == activeId)) {
        ref.read(cameraAppProvider.notifier).switchToCamera(list.first.id);
      }
    }
  }

  static const List<(String id, String label, Color color)> _paperOptions = [
    ('white', '暖白', Color(0xFFFAF8F4)),
    ('cream', '米黄', Color(0xFFEFE6D5)),
    ('black', '黑边', Color(0xFF161616)),
    ('gray', '雾灰', Color(0xFFDCDAD5)),
    ('sage', '鼠尾草', Color(0xFFCFD7CE)),
    ('frosted', '毛玻璃', Color(0xFFE7ECEF)),
  ];

  void _selectPaperStyle(String style) {
    HapticFeedback.selectionClick();
    LoneWatermarkRenderer.instantPaperStyle = style;
    setState(() => _paperStyle = style);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(loneCameraResumeTickProvider, (prev, next) {
      if (!mounted || prev == next) return;
      _resumePreview();
    });

    final st = ref.watch(cameraAppProvider);
    final camSvc = ref.watch(cameraServiceProvider);
    final notifier = ref.read(cameraAppProvider.notifier);

    final activeEntry = kAllCameras
        .where((c) => c.id == st.activeCameraId)
        .firstOrNull ??
        kAllCameras.first;
    final category = activeEntry.category;
    final categoryCameras = camerasByCategory(_selectedCategory);
    final wmOn = (st.activeWatermarkId ?? '').isNotEmpty &&
        st.activeWatermarkId != 'none';
    final aspect = _ratioAspect(st.activeRatioId, category);

    final categoryLabel = switch (category) {
      'ccd' => 'CCD',
      'instant' => '拍立得',
      _ => '胶片',
    };
    final focalLabel = st.camera?.focalLengthLabel ?? '35mm';

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // ── 1. 顶部栏：L-O-N-E 标识 + 无框单色快捷按钮 ──
            Container(
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: const BoxDecoration(
                color: AppTheme.backgroundColor,
                border: Border(
                  bottom: BorderSide(color: AppTheme.hairlineColor, width: 0.6),
                ),
              ),
              child: Row(
                children: [
                  const LoneWordmark(height: 17),
                  const Spacer(),
                  _TopActionText(
                    label: _ratioLabel(st.activeRatioId, category),
                    onTap: () => _cycleRatio(st),
                  ),
                  const SizedBox(width: 16),
                  _TopActionText(
                    label: '水印',
                    icon: Icons.subtitles_outlined,
                    activeDot: wmOn,
                    onTap: () => _toggleWatermark(st),
                  ),
                  const SizedBox(width: 16),
                  _TopActionText(
                    label: _qualityLabel(st.sharpenLevel),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      notifier.cycleSharpen();
                    },
                  ),
                  const SizedBox(width: 14),
                  _TopIconButton(
                    icon: st.timerSeconds > 0
                        ? Icons.timer_outlined
                        : Icons.timer_outlined,
                    badge: st.timerSeconds > 0 ? '${st.timerSeconds}s' : null,
                    active: st.timerSeconds > 0,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      notifier.cycleTimer();
                    },
                  ),
                  const SizedBox(width: 10),
                  _TopIconButton(
                    icon: st.flashMode == 'on'
                        ? Icons.flash_on_outlined
                        : st.flashMode == 'auto'
                            ? Icons.flash_auto_outlined
                            : Icons.flash_off_outlined,
                    active: st.flashMode != 'off',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      notifier.cycleFlash();
                    },
                  ),
                ],
              ),
            ),

            // ── 2. 中央取景框（带真实分类片边/白边/CCD 日期实时叠加） ──
            Expanded(
              child: Container(
                width: double.infinity,
                color: AppTheme.backgroundColor,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Center(
                  child: _LoneFramedViewfinder(
                    cameraId: activeEntry.id,
                    category: category,
                    aspectRatio: aspect,
                    sourceAspectRatio: camSvc.previewSourceAspectRatio,
                    paperStyle: _paperStyle,
                    showWatermark: wmOn,
                    showFlash: _showFlash,
                    countdown: _countdown,
                    textureId: camSvc.isReady ? camSvc.textureId : null,
                  ),
                ),
              ),
            ),

            // ── 3. 元信息条：PORTRA · 胶片 · 35mm + 翻转 / 导入 ──
            Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: const BoxDecoration(
                color: AppTheme.backgroundColor,
                border: Border(
                  top: BorderSide(color: AppTheme.hairlineColor, width: 0.6),
                  bottom: BorderSide(color: AppTheme.hairlineColor, width: 0.6),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${activeEntry.name} · $categoryLabel · $focalLabel',
                      style: const TextStyle(
                        color: AppTheme.warmGray,
                        fontSize: 11,
                        letterSpacing: 0.8,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _MiniOutlineBtn(
                    label: '导入',
                    onTap: _importing ? null : () => _importAndDevelop(st),
                  ),
                  const SizedBox(width: 8),
                  _MiniOutlineBtn(
                    label: '翻转镜头',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      notifier.flipCamera();
                    },
                  ),
                  const SizedBox(width: 8),
                  _MiniOutlineBtn(
                    label: _deckOpen ? '收起 ▾' : '相机 ▴',
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _deckOpen = !_deckOpen);
                    },
                  ),
                ],
              ),
            ),

            // ── 4 & 5. 可折叠相机与相纸抽屉（默认收起，把空间留给取景画面） ──
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 240),
              crossFadeState: _deckOpen
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox(width: double.infinity, height: 0),
              secondChild: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_selectedCategory == 'instant')
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 5),
                        itemCount: _paperOptions.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          final (id, label, color) = _paperOptions[i];
                          final active = _paperStyle == id;
                          return GestureDetector(
                            onTap: () => _selectPaperStyle(id),
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: active
                                    ? const Color(0xFF23201B)
                                    : const Color(0xFF151515),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: active
                                      ? AppTheme.accentColor
                                      : AppTheme.hairlineColor,
                                  width: 0.9,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 9,
                                    height: 9,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0x66FFFFFF),
                                        width: 0.6,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    label,
                                    style: TextStyle(
                                      color: active
                                          ? AppTheme.primaryColor
                                          : AppTheme.warmGray,
                                      fontSize: 11.5,
                                      fontWeight: active
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  Container(
                    height: 42,
                    decoration: const BoxDecoration(
                      color: AppTheme.backgroundColor,
                      border: Border(
                        bottom: BorderSide(
                            color: AppTheme.hairlineColor, width: 0.6),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _CategoryTab(
                          label: '胶片',
                          active: _selectedCategory == 'film',
                          onTap: () => _selectCategory('film'),
                        ),
                        const SizedBox(width: 30),
                        _CategoryTab(
                          label: 'CCD',
                          active: _selectedCategory == 'ccd',
                          onTap: () => _selectCategory('ccd'),
                        ),
                        const SizedBox(width: 30),
                        _CategoryTab(
                          label: '拍立得',
                          active: _selectedCategory == 'instant',
                          onTap: () => _selectCategory('instant'),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 82,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                      itemCount: categoryCameras.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, i) {
                        final camEntry = categoryCameras[i];
                        return SizedBox(
                          width: categoryCameras.length <= 2
                              ? (MediaQuery.of(context).size.width - 42) / 2
                              : 152,
                          child: _LoneCameraCard(
                            entry: camEntry,
                            isActive: st.activeCameraId == camEntry.id,
                            subtitle: _cameraSubtitle(camEntry),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              notifier.switchToCamera(camEntry.id);
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            // ── 6. 快门行：作品 | 双环快门 | 音效 ──
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _MiniOutlineBtn(
                    label: '作品',
                    padding:
                        const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      context.go(AppRoutes.gallery);
                    },
                  ),
                  GestureDetector(
                    onTap: () => _onShutterPressed(st),
                    child: Container(
                      width: 68,
                      height: 68,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.primaryColor,
                          width: 1.8,
                        ),
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 100),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: st.isTakingPhoto
                              ? AppTheme.accentColor
                              : AppTheme.primaryColor,
                        ),
                      ),
                    ),
                  ),
                  _MiniOutlineBtn(
                    label: _soundLabel(category, st.shutterSoundEnabled),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      notifier.setShutterSoundEnabled(!st.shutterSoundEnabled);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _cameraSubtitle(CameraEntry entry) {
    return switch (entry.category) {
      'film' => '3:2/4:3/1:1/16:9 · 35mm',
      'ccd' => entry.id == 'lone_ccd_04'
          ? '4:3/3:2/1:1/16:9 · 28mm'
          : '4:3/3:2/1:1/16:9 · 35mm',
      _ => entry.id == 'lone_inst_sq'
          ? '1:1/3:4/4:3 · Square'
          : '3:4/1:1/4:3 · Mini',
    };
  }
}

class _TopActionText extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool activeDot;
  final VoidCallback onTap;

  const _TopActionText({
    required this.label,
    this.icon,
    this.activeDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, color: AppTheme.primaryColor, size: 14),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: const TextStyle(
                  color: AppTheme.primaryColor,
                  fontSize: 12,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Container(
            width: 3,
            height: 3,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: activeDot ? AppTheme.accentColor : Colors.transparent,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopIconButton extends StatelessWidget {
  final IconData icon;
  final String? badge;
  final bool active;
  final VoidCallback onTap;

  const _TopIconButton({
    required this.icon,
    this.badge,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? AppTheme.accentColor : AppTheme.primaryColor;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(icon, color: color, size: 18),
          if (badge != null)
            Positioned(
              right: -7,
              bottom: -6,
              child: Text(
                badge!,
                style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniOutlineBtn extends StatelessWidget {
  final String label;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  const _MiniOutlineBtn({
    required this.label,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: AppTheme.hairlineColor, width: 0.8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: AppTheme.primaryColor,
            fontSize: 11,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}

class _CategoryTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _CategoryTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: active ? AppTheme.primaryColor : Colors.transparent,
              width: 1.6,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? AppTheme.primaryColor : AppTheme.warmGray,
            fontSize: 13,
            fontWeight: active ? FontWeight.w500 : FontWeight.w400,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

class _LoneCameraCard extends StatelessWidget {
  final CameraEntry entry;
  final bool isActive;
  final String subtitle;
  final VoidCallback onTap;

  const _LoneCameraCard({
    required this.entry,
    required this.isActive,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: isActive ? AppTheme.primaryColor : AppTheme.hairlineColor,
            width: isActive ? 1.1 : 0.7,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.name,
              style: TextStyle(
                color: isActive ? AppTheme.primaryColor : const Color(0xFFB8B3AA),
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                color: AppTheme.warmGray,
                fontSize: 10,
                letterSpacing: 0.3,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _LoneFramedViewfinder extends StatelessWidget {
  final String cameraId;
  final String category;
  final double aspectRatio;
  final double sourceAspectRatio;
  final String paperStyle;
  final bool showWatermark;
  final bool showFlash;
  final int countdown;
  final int? textureId;

  const _LoneFramedViewfinder({
    required this.cameraId,
    required this.category,
    required this.aspectRatio,
    required this.sourceAspectRatio,
    required this.paperStyle,
    required this.showWatermark,
    required this.showFlash,
    required this.countdown,
    required this.textureId,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final yyyy = now.year.toString();
    final yy = (now.year % 100).toString().padLeft(2, '0');
    final mm = now.month.toString().padLeft(2, '0');
    final dd = now.day.toString().padLeft(2, '0');
    final hh = now.hour.toString().padLeft(2, '0');
    final mi = now.minute.toString().padLeft(2, '0');

    final liveView = Stack(
      fit: StackFit.expand,
      children: [
        if (textureId != null)
          Builder(
            builder: (_) {
              // 使用传感器真实宽高比 previewSourceAspectRatio 渲染 Texture，杜绝拉伸与畸变
              final safeSrc = (sourceAspectRatio.isFinite &&
                      sourceAspectRatio > 0.2 &&
                      sourceAspectRatio < 5.0)
                  ? sourceAspectRatio
                  : aspectRatio;
              return FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: safeSrc >= 1 ? 1080 : 1080 * safeSrc,
                  height: safeSrc >= 1 ? 1080 / safeSrc : 1080,
                  child: Texture(textureId: textureId!),
                ),
              );
            },
          )
        else
          Container(
            color: const Color(0xFF141414),
            child: const Center(
              child: Text(
                '正在开启取景…',
                style: TextStyle(color: AppTheme.warmGray, fontSize: 12),
              ),
            ),
          ),
        // CCD 实时数码日期叠加
        if (category == 'ccd' && showWatermark)
          Positioned(
            right: 12,
            bottom: 10,
            child: Text(
              cameraId == 'lone_ccd_04'
                  ? '$yyyy/$mm/$dd $hh:$mi'
                  : '$yyyy.$mm.$dd',
              style: TextStyle(
                color: cameraId == 'lone_ccd_04'
                    ? const Color(0xFF9EE7FF)
                    : const Color(0xFFFFD966),
                fontSize: 12,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                shadows: const [
                  Shadow(color: Color(0xE6000000), offset: Offset(1, 1)),
                  Shadow(color: Color(0xE6000000), offset: Offset(-1, -1)),
                ],
              ),
            ),
          ),
        if (countdown > 0)
          Center(
            child: Text(
              '$countdown',
              style: const TextStyle(
                color: AppTheme.primaryColor,
                fontSize: 64,
                fontWeight: FontWeight.w300,
              ),
            ),
          ),
        if (showFlash) Container(color: Colors.white.withOpacity(0.75)),
      ],
    );

    if (category == 'film') {
      final stock = cameraId == 'lone_portra' ? 'LONE 400' : cameraId == 'lone_gold' ? 'LONE 200' : cameraId.toUpperCase().replaceAll('_', ' ');
      final fmt = (aspectRatio > 0.9 && aspectRatio < 1.12) ? '120' : '135';
      return AspectRatio(
        aspectRatio: aspectRatio * 0.94,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
          decoration: BoxDecoration(
            color: const Color(0xFF050505),
            border: Border.all(color: const Color(0xFF1F1E1B), width: 0.6),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 16,
                child: showWatermark
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(stock, style: _rebateStyle),
                          Text(fmt, style: _rebateStyle),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: liveView,
                ),
              ),
              SizedBox(
                height: 16,
                child: showWatermark
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('▸ $yy$mm$dd', style: _rebateStyle),
                          Text('▸ $fmt', style: _rebateStyle),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }

    if (category == 'instant') {
      final isSq = cameraId == 'lone_inst_sq' || cameraId == 'inst_sqc';
      final camTag =
          cameraId.toUpperCase().replaceAll('LONE_', '').replaceAll('_', ' ');
      final label = isSq ? '$camTag · $yyyy.$mm.$dd' : '$camTag · $yy.$mm.$dd';
      final paperBg = LoneWatermarkRenderer.instantBgColor(paperStyle);
      final paperInk = LoneWatermarkRenderer.instantInkColor(paperStyle);
      return AspectRatio(
        aspectRatio: isSq ? 0.84 : 0.68,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          color: paperBg,
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: paperStyle == 'black'
                          ? const Color(0x28FFFFFF)
                          : const Color(0x1F000000),
                      width: 0.8,
                    ),
                  ),
                  child: liveView,
                ),
              ),
              SizedBox(
                height: isSq ? 42 : 48,
                child: Center(
                  child: showWatermark
                      ? Text(
                          label,
                          style: TextStyle(
                            color: paperInk,
                            fontSize: 11,
                            fontStyle: isSq ? FontStyle.italic : FontStyle.normal,
                            fontWeight: isSq ? FontWeight.w400 : FontWeight.w300,
                            letterSpacing: 1.2,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: liveView,
    );
  }

  static const _rebateStyle = TextStyle(
    color: Color(0xFFE5A558),
    fontSize: 9,
    fontWeight: FontWeight.w500,
    letterSpacing: 1.3,
  );
}
