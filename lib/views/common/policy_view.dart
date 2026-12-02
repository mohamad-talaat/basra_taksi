import 'package:flutter/material.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

/// Shared legal-text page (privacy policy / terms) for rider and captain.
class PolicyView extends StatelessWidget {
  final String title;
  final List<Map<String, String>> sections;

  const PolicyView({
    super.key,
    required this.title,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: Text(title),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + MediaQuery.viewPaddingOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...sections.map((section) => _buildSection(context, section)),
            const SizedBox(height: 30),
            Center(
              child: Text(
                'نهاية الوثيقة',
                style: TextStyle(
                    color: context.palette.textDisabled, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, Map<String, String> section) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            section['title']!,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: context.palette.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsetsDirectional.only(start: 12),
            decoration: BoxDecoration(
                border: BorderDirectional(
                    start: BorderSide(
                        color: Colors.orange.withOpacity(0.5), width: 3))),
            child: Text(
              section['content']!,
              style: TextStyle(
                fontSize: 15,
                height: 1.8,
                color: context.palette.textPrimary,
              ),
              textAlign: TextAlign.justify,
            ),
          ),
        ],
      ),
    );
  }
}
