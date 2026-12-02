import 'package:flutter/material.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class AdditionalStopsDisplaySection extends StatelessWidget {
  final MyMapController mapController;

  const AdditionalStopsDisplaySection({
    super.key,
    required this.mapController,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.add_location_alt,
                color: Colors.orange.shade600, size: 18),
            const SizedBox(width: 8),
            Text(
              'وجهات إضافية',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: context.palette.textPrimary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Column(
          children: mapController.additionalStops.asMap().entries.map((entry) {
            int index = entry.key;
            AdditionalStop stop = entry.value;
            return Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: context.tintOf(Colors.orange),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.edgeOf(Colors.orange)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Colors.orange.shade600,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '${index + 2}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'وصول ${index + 2}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.orange.shade700,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          stop.address,
                          style: TextStyle(
                            fontSize: 13,
                            color: context.palette.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon:
                        Icon(Icons.close, size: 18, color: Colors.red.shade400),
                    onPressed: () =>
                        mapController.removeAdditionalStop(stop.id),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}
