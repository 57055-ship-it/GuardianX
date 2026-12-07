import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../providers/app_blocker_provider.dart';

class QuranPauseModal extends StatefulWidget {
  final VoidCallback? onCompleted;

  const QuranPauseModal({super.key, this.onCompleted});

  @override
  State<QuranPauseModal> createState() => _QuranPauseModalState();
}

class _QuranPauseModalState extends State<QuranPauseModal> {
  int _ayahIndex = 0;

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppBlockerProvider>(context);
    final ayah = provider.quranList[_ayahIndex];

    return Container(
      height: MediaQuery.of(context).size.height * 0.78,
      decoration: const BoxDecoration(
        color: Color(0xFF161B22),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.grey.shade700,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.menu_book, color: Color(0xFF64B5F6), size: 24),
                  const SizedBox(width: 8),
                  Text(
                    'Quran Pause (${ayah.surahName} ${ayah.surahNumber}:${ayah.ayahNumber})',
                    style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white70),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const Spacer(),
          Card(
            color: const Color(0xFF21262D),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                children: [
                  const Icon(Icons.star, color: Color(0xFFFFD580), size: 28),
                  const SizedBox(height: 16),
                  Text(
                    ayah.arabicText,
                    style: const TextStyle(
                      fontSize: 26,
                      color: Color(0xFFFFD580),
                      fontWeight: FontWeight.bold,
                      height: 1.6,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    ayah.transliteration,
                    style: const TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w500),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '"${ayah.translation}"',
                    style: const TextStyle(fontSize: 13, color: Colors.white60, fontStyle: FontStyle.italic),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.check_circle_outline, color: Colors.white),
            label: const Text(
              'I Have Read & Reflected',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
            ),
            onPressed: () {
              provider.recordCompletedPause();
              Navigator.pop(context);
              if (widget.onCompleted != null) widget.onCompleted!();
            },
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () {
              setState(() {
                _ayahIndex = (_ayahIndex + 1) % provider.quranList.length;
              });
            },
            child: const Text('Next Ayah', style: TextStyle(color: Colors.white54)),
          ),
        ],
      ),
    );
  }
}
