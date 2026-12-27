import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

/// lone 专属分类成片水印与画框渲染器
/// 在原生 GPU 调色导出后直接叠加，保证 Android / iOS 双端成片与预览完全一致。
class LoneWatermarkRenderer {
  const LoneWatermarkRenderer._();

  static bool isLoneCamera(String cameraId) => cameraId.startsWith('lone_');

  static Future<Uint8List> applyToJpeg({
    required Uint8List inputBytes,
    required String cameraId,
    required bool showDateText,
    required int jpegQuality,
    DateTime? timestamp,
  }) async {
    if (!isLoneCamera(cameraId)) return inputBytes;
    final now = timestamp ?? DateTime.now();

    final codec = await ui.instantiateImageCodec(inputBytes);
    final frame = await codec.getNextFrame();
    final src = frame.image;
    final double w = src.width.toDouble();
    final double h = src.height.toDouble();

    final isFilm = cameraId == 'lone_portra' || cameraId == 'lone_gold';
    final isCcd = cameraId == 'lone_ccd_04' || cameraId == 'lone_ccd_pro';
    final isInstant = cameraId == 'lone_inst_sq' || cameraId == 'lone_inst_mini';

    final recorder = ui.PictureRecorder();
    double outW = w;
    double outH = h;

    if (isFilm) {
      // 胶片暗黑片边 + 圆角片门 + 暖琥珀等宽/无衬线边码
      final double sidePad = (w * 0.026).roundToDouble();
      final double topPad = (h * 0.056).roundToDouble();
      final double botPad = (h * 0.056).roundToDouble();
      outW = w + sidePad * 2;
      outH = h + topPad + botPad;

      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW, outH));
      canvas.drawRect(
        Rect.fromLTWH(0, 0, outW, outH),
        Paint()..color = const Color(0xFF050505),
      );

      final gateRect = Rect.fromLTWH(sidePad, topPad, w, h);
      final double radius = (w < h ? w : h) * 0.016;
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(gateRect, Radius.circular(radius)),
      );
      canvas.drawImage(src, Offset(sidePad, topPad), Paint());
      canvas.restore();

      if (showDateText) {
        final stock = cameraId == 'lone_portra' ? 'LONE 400' : 'LONE 200';
        final ratio = w / h;
        final fmt = (ratio > 0.9 && ratio < 1.12) ? '120' : '135';
        final yy = (now.year % 100).toString().padLeft(2, '0');
        final mm = now.month.toString().padLeft(2, '0');
        final dd = now.day.toString().padLeft(2, '0');

        final double fs = (topPad * 0.40).clamp(12.0, 96.0);
        final style = TextStyle(
          color: const Color(0xFFE5A558),
          fontSize: fs,
          fontWeight: FontWeight.w500,
          letterSpacing: fs * 0.14,
          height: 1.0,
        );

        _paintText(canvas, stock, style, Offset(sidePad + fs * 0.35, (topPad - fs) / 2), alignRight: false);
        _paintText(canvas, fmt, style, Offset(outW - sidePad - fs * 0.35, (topPad - fs) / 2), alignRight: true);
        _paintText(
          canvas,
          '▸ $yy$mm$dd',
          style,
          Offset(sidePad + fs * 0.35, topPad + h + (botPad - fs) / 2),
          alignRight: false,
        );
        _paintText(
          canvas,
          '▸ $fmt',
          style,
          Offset(outW - sidePad - fs * 0.35, topPad + h + (botPad - fs) / 2),
          alignRight: true,
        );
      }
    } else if (isCcd) {
      // CCD 无边框 + 画面内硬边等宽数码日期（无红晕）
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW, outH));
      canvas.drawImage(src, Offset.zero, Paint());

      if (showDateText) {
        final yyyy = now.year.toString();
        final mm = now.month.toString().padLeft(2, '0');
        final dd = now.day.toString().padLeft(2, '0');
        final hh = now.hour.toString().padLeft(2, '0');
        final mi = now.minute.toString().padLeft(2, '0');

        final isCool = cameraId == 'lone_ccd_04';
        final dateStr = isCool ? '$yyyy/$mm/$dd $hh:$mi' : '$yyyy.$mm.$dd';
        final textColor = isCool ? const Color(0xFF9EE7FF) : const Color(0xFFFFD966);
        final double fs = (w * 0.032).clamp(14.0, 110.0);

        final tp = TextPainter(
          text: TextSpan(
            text: dateStr,
            style: TextStyle(
              color: textColor,
              fontSize: fs,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
              letterSpacing: fs * 0.06,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final dx = w - tp.width - w * 0.045;
        final dy = h - tp.height - h * 0.042;

        // 1px 硬边深色描边保证亮暗背景都清晰可读
        final strokeTp = TextPainter(
          text: TextSpan(
            text: dateStr,
            style: TextStyle(
              fontSize: fs,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
              letterSpacing: fs * 0.06,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = (fs * 0.10).clamp(1.2, 5.0)
                ..color = const Color(0xD90A0A0A),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        strokeTp.paint(canvas, Offset(dx, dy));
        tp.paint(canvas, Offset(dx, dy));
      }
    } else if (isInstant) {
      // 拍立得暖白哑光相纸宽底边
      final double sidePad = (w * 0.052).roundToDouble();
      final double topPad = (w * 0.052).roundToDouble();
      final double botPad =
          (h * (cameraId == 'lone_inst_mini' ? 0.21 : 0.17)).roundToDouble();
      outW = w + sidePad * 2;
      outH = h + topPad + botPad;

      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW, outH));
      canvas.drawRect(
        Rect.fromLTWH(0, 0, outW, outH),
        Paint()..color = const Color(0xFFFAF8F4),
      );
      canvas.drawImage(src, Offset(sidePad, topPad), Paint());

      // 内框极细暗线模拟真实相纸窗口压边
      canvas.drawRect(
        Rect.fromLTWH(sidePad, topPad, w, h),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x1F000000),
      );

      if (showDateText) {
        final yyyy = now.year.toString();
        final yy = (now.year % 100).toString().padLeft(2, '0');
        final mm = now.month.toString().padLeft(2, '0');
        final dd = now.day.toString().padLeft(2, '0');
        final isSq = cameraId == 'lone_inst_sq';
        final label = isSq ? 'INST SQ · $yyyy.$mm.$dd' : 'INST MINI · $yy.$mm.$dd';
        final double fs = (botPad * 0.21).clamp(13.0, 84.0);

        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
              color: const Color(0xFF3A3732),
              fontSize: fs,
              fontStyle: isSq ? FontStyle.italic : FontStyle.normal,
              fontWeight: isSq ? FontWeight.w400 : FontWeight.w300,
              fontFamily: isSq ? 'serif' : null,
              letterSpacing: fs * 0.10,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        final dx = (outW - tp.width) / 2;
        final dy = topPad + h + (botPad - tp.height) / 2;
        tp.paint(canvas, Offset(dx, dy));
      }
    }

    final picture = recorder.endRecording();
    final rendered = await picture.toImage(outW.round(), outH.round());
    final byteData = await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);
    src.dispose();
    rendered.dispose();

    if (byteData == null) return inputBytes;
    final raw = img.Image.fromBytes(
      width: outW.round(),
      height: outH.round(),
      bytes: byteData.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    return Uint8List.fromList(img.encodeJpg(raw, quality: jpegQuality));
  }

  static void _paintText(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset anchor, {
    required bool alignRight,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final x = alignRight ? anchor.dx - tp.width : anchor.dx;
    tp.paint(canvas, Offset(x, anchor.dy));
  }
}
