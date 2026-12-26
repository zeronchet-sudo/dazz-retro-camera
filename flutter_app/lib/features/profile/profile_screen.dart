import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/lone_config.dart';
import '../../core/theme.dart';
import '../../models/camera_registry.dart';
import '../../router/app_router.dart';
import '../../services/subscription_service.dart';
import '../camera/camera_manager_screen.dart';
import '../../widgets/lone_wordmark.dart';

/// lone「我的」页面
/// 极简列表布局：品牌状态、已解锁相机管理、会员订阅、基础设置、隐私政策与用户协议
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPro = ref.watch(subscriptionServiceProvider);
    final totalCameras = kAllCameras.length;
    final unlockedCount = isPro
        ? totalCameras
        : kAllCameras.where((c) => !c.premium).length;

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        title: const Text('我的'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(0.6),
          child: Divider(height: 0.6),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        children: [
          // 品牌标识与会员状态（扁平发丝线框，无渐变）
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            decoration: BoxDecoration(
              color: AppTheme.surfaceColor,
              border: Border.all(color: AppTheme.hairlineColor, width: 0.8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const LoneWordmark(height: 24),
                      const SizedBox(height: 6),
                      Text(
                        '全部免费 · 全部 $totalCameras 台相机已开放',
                        style: const TextStyle(
                          color: AppTheme.warmGray,
                          fontSize: 12,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color:
                          isPro ? AppTheme.accentColor : AppTheme.hairlineColor,
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    'FREE',
                    style: TextStyle(
                      color:
                          isPro ? AppTheme.accentColor : AppTheme.warmGray,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 28),
          const _SectionLabel('相机与权益'),
          const SizedBox(height: 8),
          _ProfileRow(
            title: '已解锁相机管理',
            trailingText: '$unlockedCount / $totalCameras',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CameraManagerScreen(),
                ),
              );
            },
          ),
          const Divider(),
          _ProfileRow(
            title: '会员订阅',
            trailingText: '全部免费',
            accentTrailing: false,
            onTap: () => context.push(AppRoutes.subscription),
          ),

          const SizedBox(height: 28),
          const _SectionLabel('通用'),
          const SizedBox(height: 8),
          _ProfileRow(
            title: '基础设置',
            trailingText: '快门 / 辅助线 / 镜像',
            onTap: () => context.push(AppRoutes.settings),
          ),

          const SizedBox(height: 28),
          const _SectionLabel('条款与声明'),
          const SizedBox(height: 8),
          _ProfileRow(
            title: '隐私政策',
            onTap: () => _showLegalSheet(
              context,
              title: '隐私政策',
              body: 'lone 仅申请静态拍照必需的相机与相册读写权限，不申请麦克风或录音权限。'
                  '所有照片均在设备本地 GPU 管线完成处理并直接保存至系统相册，'
                  '我们不会上传或分析您的私人影像内容。\n\n'
                  '（上架前请替换为正式在线隐私政策链接）',
            ),
          ),
          const Divider(),
          _ProfileRow(
            title: '用户协议',
            onTap: () => _showLegalSheet(
              context,
              title: '用户协议',
              body: '感谢使用 lone。本应用为静态复古相机模拟器，提供胶片、CCD 与拍立得三类虚拟相机。'
                  '订阅与买断权益通过 Apple App Store / Google Play 官方内购体系结算，'
                  '您可在对应商店账户中随时管理或恢复购买。\n\n'
                  '（上架前请替换为正式在线用户协议链接）',
            ),
          ),

          const SizedBox(height: 36),
          const Center(
            child: Text(
              'lone · Photo Only Edition',
              style: TextStyle(
                color: AppTheme.warmGray,
                fontSize: 10,
                letterSpacing: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showLegalSheet(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppTheme.primaryColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.0,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close,
                        color: AppTheme.warmGray, size: 18),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 16),
              Text(
                body,
                style: const TextStyle(
                  color: AppTheme.warmGray,
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppTheme.warmGray,
        fontSize: 11,
        letterSpacing: 1.4,
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  final String title;
  final String? trailingText;
  final bool accentTrailing;
  final VoidCallback onTap;

  const _ProfileRow({
    required this.title,
    this.trailingText,
    this.accentTrailing = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: AppTheme.primaryColor,
                  fontSize: 14,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            if (trailingText != null) ...[
              Text(
                trailingText!,
                style: TextStyle(
                  color: accentTrailing
                      ? AppTheme.accentColor
                      : AppTheme.warmGray,
                  fontSize: 12,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(width: 6),
            ],
            const Icon(
              Icons.chevron_right,
              color: AppTheme.warmGray,
              size: 16,
            ),
          ],
        ),
      ),
    );
  }
}
