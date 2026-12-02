// import 'package:flutter/material.dart';

// class RatingWidgets {
//   // تصميم النجوم
//   static Widget buildStars(double value, {double size = 18}) {
//     return Row(
//       mainAxisAlignment: MainAxisAlignment.center,
//       children: List.generate(5, (i) {
//         final filled = value >= i + 1;
//         final half = !filled && value > i && value < i + 1;
//         return Icon(
//           half ? Icons.star_half_rounded : Icons.star_rounded,
//           size: size,
//           color: (filled || half) ? Colors.amber.shade400 : Colors.white38,
//         );
//       }),
//     );
//   }

//   // تصميم صف النجوم (النجمة + البار + العدد)
//   static Widget buildStarRow(int star, int count, double ratio, [colorForStar]) {
//     final color = colorForStar(star);
//     return Padding(
//       padding: const EdgeInsets.symmetric(vertical: 6),
//       child: Row(
//         children: [
//           SizedBox(width: 30, child: Text('$star', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
//           const Icon(Icons.star_rounded, size: 14, color: Colors.amber),
//           const SizedBox(width: 8),
//           Expanded(
//             child: ClipRRect(
//               borderRadius: BorderRadius.circular(8),
//               child: LinearProgressIndicator(
//                 value: ratio,
//                 minHeight: 8,
//                 backgroundColor: context.palette.surfaceVariant,
//                 valueColor: AlwaysStoppedAnimation<Color>(color),
//               ),
//             ),
//           ),
//           const SizedBox(width: 10),
//           SizedBox(width: 40, child: Text('$count', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
//         ],
//       ),
//     );
//   }

//   static Color colorForStar(int star) {
//     switch (star) {
//       case 5: return Colors.green.shade600;
//       case 4: return Colors.lightGreen.shade500;
//       case 3: return Colors.amber.shade500;
//       case 2: return Colors.orange.shade600;
//       default: return Colors.red.shade600;
//     }
//   }
// }