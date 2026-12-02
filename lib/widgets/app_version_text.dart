import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// "Version x.y.z" (Arabic label) read from the installed build, so the About
/// screens never show a stale hardcoded version.
class AppVersionText extends StatelessWidget {
  const AppVersionText({super.key, this.style});

  final TextStyle? style;

  static final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (context, snap) {
        final v = snap.data?.version ?? '';
        return Text(
          v.isEmpty
              ? '\u200B'
              : '\u0627\u0644\u0625\u0635\u062F\u0627\u0631 $v',
          style: style,
        );
      },
    );
  }
}
