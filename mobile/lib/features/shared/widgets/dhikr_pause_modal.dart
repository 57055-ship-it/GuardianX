import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../providers/app_blocker_provider.dart';

class DhikrPauseModal extends StatefulWidget {
  final VoidCallback? onCompleted;

  const DhikrPauseModal({super.key, this.onCompleted});

  @override
  State<DhikrPauseModal> createState() => _DhikrPauseModalState();
}

class _DhikrPauseModalState extends State<DhikrPauseModal> with SingleTickerProviderStateMixin {
  int _count = 0;
  int _dhikrIndex = 0;
  late AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      lowerBound: 0.95,
      upperBound: 1.05,
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  void _handleTap(int targetCount) {
    HapticFeedback.lightImpact();
    _animController.forward().then((_) => _animController.reverse());

    setState(() {
      _count++;
    });

    if (_count >= targetCount) {
      HapticFeedback.mediumImpact();
      final provider = Provider.of<AppBlockerProvider>(context, listen: false);
      provider.recordCompletedPause();

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green, size: 28),
              SizedBox(width: 10),
              Text('Pause Complete'),
            ],
          ),
          content: const Text(
            'MashaAllah! You remembered Allah before opening your app. You may now continue.',
            style: TextStyle(fontSize: 14),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(ctx); // pop dialog
                Navigator.pop(context); // pop modal
                if (widget.onCompleted != null) widget.onCompleted!();
              },
              child: const Text('Continue to App', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppBlockerProvider>(context);
    final dhikr = provider.dhikrList[_dhikrIndex];
    final double progress = _count / dhikr.targetCount;

    return Container(
      height: MediaQuery.of(context).size.height * 0.82,
      decoration: const BoxDecoration(
        color: Color(0xFF1C1B1F),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.grey.shade700,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.spa, color: Color(0xFFFFD580), size: 22),
                  SizedBox(width: 8),
                  Text(
                    'Mindful Pause',
                    style: TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white70),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Dhikr Switcher
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(provider.dhikrList.length, (idx) {
                final isSel = idx == _dhikrIndex;
                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: ChoiceChip(
                    label: Text(
                      provider.dhikrList[idx].transliteration,
                      style: TextStyle(color: isSel ? Colors.black : Colors.white70, fontWeight: FontWeight.bold),
                    ),
                    selected: isSel,
                    selectedColor: const Color(0xFFFFD580),
                    backgroundColor: Colors.grey.shade900,
                    onSelected: (_) {
                      setState(() {
                        _dhikrIndex = idx;
                        _count = 0;
                      });
                    },
                  ),
                );
              }),
            ),
          ),
          const Spacer(),
          // Arabic Phrase
          Text(
            dhikr.arabic,
            style: const TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.bold,
              color: Color(0xFFFFD580),
              fontFamily: 'serif',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Text(
            dhikr.transliteration,
            style: const TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '"${dhikr.translation}"',
            style: const TextStyle(fontSize: 14, color: Colors.white60, fontStyle: FontStyle.italic),
            textAlign: TextAlign.center,
          ),
          const Spacer(),
          // Tap Counter Ring
          GestureDetector(
            onTap: () => _handleTap(dhikr.targetCount),
            child: ScaleTransition(
              scale: _animController,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 180,
                    height: 180,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 10,
                      backgroundColor: Colors.grey.shade800,
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFFD580)),
                    ),
                  ),
                  Container(
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary.withOpacity(0.9),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.4),
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$_count',
                          style: const TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '/ ${dhikr.targetCount}',
                          style: const TextStyle(fontSize: 14, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Tap circle to count 33 Dhikr before app opens',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}
