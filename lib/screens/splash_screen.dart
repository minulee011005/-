import 'package:material_ui/material_ui.dart';

import '../data/song_repository.dart';
import '../theme/brand.dart';
import 'song_list_screen.dart';

/// 앱을 켜면 처음 잠깐 보이는 화면: 로고 + 이름 + 슬로건.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.repository,
    this.duration = const Duration(milliseconds: 1800),
  });

  final SongRepository repository;
  final Duration duration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.duration, () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, _, _) =>
              SongListScreen(repository: widget.repository),
          transitionsBuilder: (_, anim, _, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
      );
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandLogo(width: 200),
              const SizedBox(height: 28),
              const Text(
                '여주린노',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.bold,
                  color: Brand.brown,
                ),
              ),
              const SizedBox(height: 10),
              const Slogan(fontSize: 16),
            ],
          ),
        ),
      ),
    );
  }
}
