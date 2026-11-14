import 'package:basra_taksi/services/map_services/map_preload_helper.dart';
import 'package:flutter/material.dart';

mixin MapPreloadMixin<T extends StatefulWidget> on State<T> {
  bool _hasTriedPreload = false;

  @override
  void initState() {
    super.initState();
    _tryPreloadMap();
  }

  Future<void> _tryPreloadMap() async {
    if (_hasTriedPreload) return;
    _hasTriedPreload = true;

    await Future.delayed(const Duration(seconds: 5));

    if (!mounted) return;

    await MapPreloadHelper.preloadAfterLogin(context);
  }
}
