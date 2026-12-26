// camera_registry.dart
// Central registry for all available lone cameras.
// Each camera is loaded from its JSON asset file.

import 'package:flutter/services.dart';
import 'camera_definition.dart';

/// Metadata for a camera entry in the registry (lightweight, no full parse).
class CameraEntry {
  final String id;
  final String name;
  final String assetPath;
  final String category; // 'film' | 'ccd' | 'instant'
  final String? focalLengthLabel;
  final bool premium;
  final int sortOrder;

  /// 相机图标 asset 路径（用于相机选择器和快门行）
  final String? iconPath;

  /// 样片图片 asset 路径列表（用于样片页面展示）
  final List<String> samplePhotos;

  /// 相机简短描述
  final String description;

  /// 风格标签
  final List<String> tags;

  const CameraEntry({
    required this.id,
    required this.name,
    required this.assetPath,
    required this.category,
    this.focalLengthLabel,
    this.premium = false,
    this.sortOrder = 0,
    this.iconPath,
    this.samplePhotos = const [],
    this.description = '',
    this.tags = const [],
  });
}

/// lone 默认相机排序：先展示 3 台免费验证主力机（PORTRA / CCD 04 / INST SQ），再展示 3 台 PRO 机型
const List<String> kDefaultCameraOrder = [
  'lone_portra',
  'lone_ccd_04',
  'lone_inst_sq',
  'lone_gold',
  'lone_ccd_pro',
  'lone_inst_mini',
];

/// Widget / 快捷启动默认相机顺序。
const List<String> kWidgetLaunchCameraOrder = [
  'lone_portra',
  'lone_ccd_04',
  'lone_inst_sq',
  'lone_gold',
  'lone_ccd_pro',
  'lone_inst_mini',
];

/// lone 首批 3 大品类、6 台原创虚拟相机
const List<CameraEntry> kAllCameras = [
  // ── 胶片系列（Film）────────────────────────────────────────────────────────
  CameraEntry(
    id: 'lone_portra',
    name: 'PORTRA',
    assetPath: 'assets/cameras/lone_portra.json',
    category: 'film',
    focalLengthLabel: '35mm',
    premium: false,
    sortOrder: 10,
    iconPath: 'assets/thumbnails/cameras/fqs_icon.jpg',
    description: '温暖自然、柔和肤色、细腻颗粒，日常人像与静物首选。',
    tags: ['胶片', '温暖', '柔和肤色', '细腻颗粒'],
  ),
  CameraEntry(
    id: 'lone_gold',
    name: 'GOLD',
    assetPath: 'assets/cameras/lone_gold.json',
    category: 'film',
    focalLengthLabel: '35mm',
    premium: false,
    sortOrder: 20,
    iconPath: 'assets/thumbnails/cameras/cpm35_icon.jpg',
    description: '暖金街拍色调、中等对比度、明显银盐颗粒与轻微漏光。',
    tags: ['胶片', '暖金', '街拍', '免费'],
  ),

  // ── CCD 系列 ──────────────────────────────────────────────────────────────
  CameraEntry(
    id: 'lone_ccd_04',
    name: 'CCD 04',
    assetPath: 'assets/cameras/lone_ccd_04.json',
    category: 'ccd',
    focalLengthLabel: '35mm',
    premium: false,
    sortOrder: 30,
    iconPath: 'assets/thumbnails/cameras/ccd_r_icon.jpg',
    description: '冷调高反差千禧数码质感，带轻微锐化、色散与直闪氛围。',
    tags: ['CCD', '冷调', '高反差', '直闪'],
  ),
  CameraEntry(
    id: 'lone_ccd_pro',
    name: 'CCD PRO',
    assetPath: 'assets/cameras/lone_ccd_pro.json',
    category: 'ccd',
    focalLengthLabel: '38mm',
    premium: false,
    sortOrder: 40,
    iconPath: 'assets/thumbnails/cameras/d_classic_icon.jpg',
    description: '略带暖黄的早期数码感，柔和锐化与克制噪点。',
    tags: ['CCD', '暖黄', '早期数码', '免费'],
  ),

  // ── 拍立得系列（Instant）───────────────────────────────────────────────────
  CameraEntry(
    id: 'lone_inst_sq',
    name: 'INST SQ',
    assetPath: 'assets/cameras/lone_inst_sq.json',
    category: 'instant',
    focalLengthLabel: '35mm',
    premium: false,
    sortOrder: 50,
    iconPath: 'assets/thumbnails/cameras/inst_sq_icon.jpg',
    description: '1:1 正方形经典白边相纸（底部留宽），微褪色复古感。',
    tags: ['拍立得', '1:1', '白边相纸', '微褪色'],
  ),
  CameraEntry(
    id: 'lone_inst_mini',
    name: 'INST MINI',
    assetPath: 'assets/cameras/lone_inst_mini.json',
    category: 'instant',
    focalLengthLabel: '35mm',
    premium: false,
    sortOrder: 60,
    iconPath: 'assets/thumbnails/cameras/inst_c_icon.png',
    description: '3:4 竖版经典白边相纸（底部留宽），清透日系空气感。',
    tags: ['拍立得', '3:4', '白边相纸', '日系', '免费'],
  ),
];

/// 按三大核心品类过滤相机列表（film / ccd / instant）
List<CameraEntry> camerasByCategory(String category) {
  return kAllCameras.where((e) => e.category == category).toList(growable: false);
}

/// Load a full CameraDefinition by camera id.
Future<CameraDefinition> loadCamera(String cameraId) async {
  final entry = kAllCameras.firstWhere(
    (e) => e.id == cameraId,
    orElse: () => kAllCameras.first,
  );
  final jsonStr = await rootBundle.loadString(entry.assetPath);
  return CameraDefinition.fromJsonString(jsonStr);
}
