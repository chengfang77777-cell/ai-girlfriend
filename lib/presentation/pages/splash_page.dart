import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'home_page.dart';

/// 启动画面：淡入一下就进主页，不让你白等。
/// （原来固定播 2 秒；她加载模型要的时间，主页上有“她正在过来”接着。）
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      duration: const Duration(milliseconds: 420), vsync: this);

  @override
  void initState() {
    super.initState();
    _controller.forward().whenComplete(() {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, __, ___) => const HomePage(),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ));
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _controller, curve: Curves.easeOut),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.favorite_rounded, size: 40, color: AppTheme.accentPink),
            const SizedBox(height: 18),
            Text('AI 女友',
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(letterSpacing: 2)),
          ]),
        ),
      ),
    );
  }
}
