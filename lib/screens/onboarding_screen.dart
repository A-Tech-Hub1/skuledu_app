import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'login_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  Timer? _autoSlideTimer;
  int _currentIndex = 0;

  static const Color _navy = Color(0xFF0B2942);
  static const Color _navyDeep = Color(0xFF061829);
  static const Color _teal = Color(0xFF00A896);

  static const List<_OnboardingSlide> _slides = [
    _OnboardingSlide(
      imageAsset: 'assets/images/onboarding_1.jpg',
      fallbackIcon: Icons.menu_book_rounded,
      tag: 'SMART LEARNING',
      title: 'Learn Together',
      subtitle: 'Keep every learner, class, and lesson moving forward.',
    ),
    _OnboardingSlide(
      imageAsset: 'assets/images/onboarding_2.jpg',
      fallbackIcon: Icons.fact_check_rounded,
      tag: 'OFFLINE-READY',
      title: 'Teach Smarter',
      subtitle: 'Take daily attendance and record marks fast — even offline.',
    ),
    _OnboardingSlide(
      imageAsset: 'assets/images/onboarding_3.jpg',
      fallbackIcon: Icons.school_rounded,
      tag: 'CONNECTED SCHOOL',
      title: 'Grow Stronger',
      subtitle: 'One trusted workspace for teachers, bursars, and school leaders.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _startAutoSlide();
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (!mounted || !_pageController.hasClients) return;
      if (_currentIndex >= _slides.length - 1) {
        timer.cancel();
        return;
      }
      _pageController.nextPage(
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  Future<void> _goToLogin() async {
    _autoSlideTimer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_onboarding', true);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (_, _, _) => const LoginScreen(),
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: animation,
          child: child,
        ),
      ),
    );
  }

  void _onNextPressed() {
    if (_currentIndex < _slides.length - 1) {
      _autoSlideTimer?.cancel();
      _pageController.nextPage(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
      _startAutoSlide();
    } else {
      _goToLogin();
    }
  }

  void _jumpToSlide(int index) {
    _autoSlideTimer?.cancel();
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
    _startAutoSlide();
  }

  Widget _buildBrandBadge({bool lightText = true}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(11),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Image.asset(
            'assets/images/skuledu_logo.png',
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(
              Icons.school_rounded,
              color: _navy,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'SkulEdu',
          style: TextStyle(
            color: lightText ? Colors.white : _navy,
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }

  Widget _buildSlidePhoto(_OnboardingSlide slide) {
    return Image.asset(
      slide.imageAsset,
      fit: BoxFit.cover,
      alignment: const Alignment(0, -0.35),
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [_navyDeep, _navy, Color(0xFF0E5E6F)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Center(
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.10),
              border: Border.all(color: _teal.withValues(alpha: 0.55), width: 2),
            ),
            child: Icon(
              slide.fallbackIcon,
              color: const Color(0xFF5EEAD4),
              size: 52,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDots({required bool darkMode}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(_slides.length, (idx) {
        final active = idx == _currentIndex;
        return GestureDetector(
          onTap: () => _jumpToSlide(idx),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.only(right: 8),
            width: active ? 28 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: active
                  ? _teal
                  : (darkMode
                      ? Colors.white.withValues(alpha: 0.38)
                      : _navy.withValues(alpha: 0.18)),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    final slide = _slides[_currentIndex];
    final isLast = _currentIndex == _slides.length - 1;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final screenH = MediaQuery.of(context).size.height;
    final compact = screenH < 670;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed swipeable photos
          GestureDetector(
            onPanDown: (_) => _autoSlideTimer?.cancel(),
            child: PageView.builder(
              controller: _pageController,
              itemCount: _slides.length,
              onPageChanged: (index) {
                setState(() => _currentIndex = index);
                if (index < _slides.length - 1) {
                  _startAutoSlide();
                } else {
                  _autoSlideTimer?.cancel();
                }
              },
              itemBuilder: (_, index) => _buildSlidePhoto(_slides[index]),
            ),
          ),

          // Readable dark gradient overlay at top & bottom
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.25, 0.56, 1.0],
                  colors: [
                    _navyDeep.withValues(alpha: 0.58),
                    Colors.transparent,
                    _navyDeep.withValues(alpha: 0.35),
                    _navyDeep.withValues(alpha: 0.96),
                  ],
                ),
              ),
            ),
          ),

          // Top bar: brand + Skip
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildBrandBadge(lightText: true),
                    if (!isLast)
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.black.withValues(alpha: 0.28),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        onPressed: _goToLogin,
                        child: const Text(
                          'Skip',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Bottom overlay: copy, dots, full-width Next / Get Started (no Back option)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                (bottomInset > 0 ? bottomInset : 18) + (compact ? 6 : 14),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.08),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Column(
                      key: ValueKey(_currentIndex),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _teal.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: _teal.withValues(alpha: 0.55),
                            ),
                          ),
                          child: Text(
                            slide.tag,
                            style: const TextStyle(
                              color: Color(0xFF5EEAD4),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        SizedBox(height: compact ? 10 : 14),
                        Text(
                          slide.title,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: compact ? 29 : 34,
                            fontWeight: FontWeight.w800,
                            height: 1.12,
                            letterSpacing: -0.5,
                          ),
                        ),
                        SizedBox(height: compact ? 8 : 10),
                        Text(
                          slide.subtitle,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: compact ? 14.5 : 15.5,
                            height: 1.45,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 18 : 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildDots(darkMode: true),
                      Text(
                        '${_currentIndex + 1} / ${_slides.length}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 16 : 20),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _teal,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _onNextPressed,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            isLast ? 'Get Started' : 'Next',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            isLast
                                ? Icons.login_rounded
                                : Icons.arrow_forward_rounded,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(BuildContext context) {
    final slide = _slides[_currentIndex];
    final isLast = _currentIndex == _slides.length - 1;

    return Row(
      children: [
        // Left: Moving visual showcase
        Expanded(
          flex: 6,
          child: Container(
            color: _navyDeep,
            padding: const EdgeInsets.all(28),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    controller: _pageController,
                    itemCount: _slides.length,
                    onPageChanged: (index) {
                      setState(() => _currentIndex = index);
                      if (index < _slides.length - 1) {
                        _startAutoSlide();
                      } else {
                        _autoSlideTimer?.cancel();
                      }
                    },
                    itemBuilder: (_, index) => _buildSlidePhoto(_slides[index]),
                  ),
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            _navyDeep.withValues(alpha: 0.35),
                            Colors.transparent,
                            _navyDeep.withValues(alpha: 0.65),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 24,
                    left: 24,
                    child: _buildBrandBadge(lightText: true),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Right: Clean copy & forward-only controls (no Back option)
        Expanded(
          flex: 5,
          child: Container(
            color: Colors.white,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 52, vertical: 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _goToLogin,
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF475569),
                        ),
                        child: Text(isLast ? 'Go to Login' : 'Skip Intro'),
                      ),
                    ),
                    const Spacer(),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      child: Column(
                        key: ValueKey('desk_$_currentIndex'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _teal.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              slide.tag,
                              style: const TextStyle(
                                color: _teal,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            slide.title,
                            style: const TextStyle(
                              color: _navy,
                              fontSize: 42,
                              fontWeight: FontWeight.w800,
                              height: 1.12,
                              letterSpacing: -0.6,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            slide.subtitle,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 17,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 36),
                    _buildDots(darkMode: false),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _onNextPressed,
                        icon: Icon(
                          isLast
                              ? Icons.login_rounded
                              : Icons.arrow_forward_rounded,
                          size: 20,
                        ),
                        label: Text(
                          isLast ? 'Get Started' : 'Next',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      'SkulEdu Systems • Built for Ugandan Schools',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 860;
    return Scaffold(
      backgroundColor: _navyDeep,
      body: isDesktop
          ? _buildDesktopLayout(context)
          : _buildMobileLayout(context),
    );
  }
}

class _OnboardingSlide {
  final String imageAsset;
  final IconData fallbackIcon;
  final String tag;
  final String title;
  final String subtitle;

  const _OnboardingSlide({
    required this.imageAsset,
    required this.fallbackIcon,
    required this.tag,
    required this.title,
    required this.subtitle,
  });
}