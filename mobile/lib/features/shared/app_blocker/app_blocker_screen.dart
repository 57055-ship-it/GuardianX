import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../models/app_blocker_model.dart';
import '../../../providers/app_blocker_provider.dart';
import '../widgets/dhikr_pause_modal.dart';
import '../widgets/quran_pause_modal.dart';

class AppBlockerScreen extends StatefulWidget {
  const AppBlockerScreen({super.key});

  @override
  State<AppBlockerScreen> createState() => _AppBlockerScreenState();
}

class _AppBlockerScreenState extends State<AppBlockerScreen> {
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppBlockerProvider>(context);
    final prayerStatus = provider.getPrayerLockStatus();
    final isLocked = prayerStatus['isLocked'] as bool;

    final filteredApps = provider.apps.where((app) {
      if (_searchQuery.isEmpty) return true;
      return app.appName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          app.category.toLowerCase().contains(_searchQuery.toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.mosque, color: AppColors.primary, size: 22),
            SizedBox(width: 8),
            Text('Salah Focus & App Blocker'),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.shield_outlined),
            tooltip: 'Check Platform Permissions',
            onPressed: () async {
              final scaffoldMessenger = ScaffoldMessenger.of(context);
              final ok = await provider.requestPermissions();
              if (mounted) {
                scaffoldMessenger.showSnackBar(
                  SnackBar(
                    content: Text(ok
                        ? 'App Blocking Permissions Active!'
                        : 'Please grant Usage & Display permissions in system settings.'),
                  ),
                );
              }
            },
          ),
        ],
      ),
      body: provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Hero Header Card
                  Card(
                    elevation: 3,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    color: isLocked ? const Color(0xFF2C1E12) : const Color(0xFF1E2836),
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isLocked ? Colors.amber.shade700 : AppColors.primary,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  isLocked ? 'SALAH FOCUS ACTIVE' : 'SCHEDULED LOCK',
                                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                ),
                              ),
                              Row(
                                children: [
                                  const Icon(Icons.spa, color: Color(0xFFFFD580), size: 18),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${provider.todayPausesCompleted} Pauses Done Today',
                                    style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Scroll less. Pray on time.',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            prayerStatus['message'] as String,
                            style: const TextStyle(fontSize: 13, color: Colors.white70),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFFFD580),
                                    side: const BorderSide(color: Color(0xFFFFD580)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  icon: const Icon(Icons.play_circle_fill, size: 18),
                                  label: const Text('Try Dhikr Pause'),
                                  onPressed: () {
                                    showModalBottomSheet(
                                      context: context,
                                      isScrollControlled: true,
                                      backgroundColor: Colors.transparent,
                                      builder: (ctx) => const DhikrPauseModal(),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: Colors.white38),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  icon: const Icon(Icons.menu_book, size: 18),
                                  label: const Text('Try Quran Pause'),
                                  onPressed: () {
                                    showModalBottomSheet(
                                      context: context,
                                      isScrollControlled: true,
                                      backgroundColor: Colors.transparent,
                                      builder: (ctx) => const QuranPauseModal(),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),
                  // Rules Selector
                  const Text(
                    'Set Your Rules',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Choose how distractions are guarded throughout your day.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _buildRuleChip(
                          context,
                          ruleType: RuleType.salahFocus,
                          title: 'Salah Focus',
                          subtitle: 'Locked during 5 prayers',
                          icon: Icons.mosque,
                        ),
                        _buildRuleChip(
                          context,
                          ruleType: RuleType.allDay,
                          title: 'All Day (Brick)',
                          subtitle: 'Locked around the clock',
                          icon: Icons.lock,
                        ),
                        _buildRuleChip(
                          context,
                          ruleType: RuleType.schedule,
                          title: 'Night Schedule',
                          subtitle: 'Locked 9 PM to 7 AM',
                          icon: Icons.nightlight_round,
                        ),
                        _buildRuleChip(
                          context,
                          ruleType: RuleType.dailyLimit,
                          title: 'Daily Limit',
                          subtitle: '1h a day, then locked',
                          icon: Icons.timer,
                        ),
                        _buildRuleChip(
                          context,
                          ruleType: RuleType.preset,
                          title: 'Presets',
                          subtitle: 'Jummah & Taraweeh',
                          icon: Icons.bookmark,
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),
                  // Pause Type Selector
                  const Text(
                    'Mindful Interventions (Pauses)',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'What turns a mindless app open into dhikr or reflection?',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _buildPauseOptionTile(
                        context,
                        type: PauseType.dhikr,
                        title: 'Dhikr Counter',
                        desc: '33 SubhanAllah',
                        icon: Icons.spa,
                      ),
                      const SizedBox(width: 10),
                      _buildPauseOptionTile(
                        context,
                        type: PauseType.quran,
                        title: 'Quran Ayah',
                        desc: 'Read a verse',
                        icon: Icons.menu_book,
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),
                  // Blocked Apps Section
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Target Apps to Shield',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${provider.blockedAppsCount} apps currently shielded',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Search app name or category...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _searchQuery = val;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: filteredApps.length,
                    itemBuilder: (context, index) {
                      final app = filteredApps[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: app.isBlocked
                                ? AppColors.primary.withOpacity(0.15)
                                : Colors.grey.withOpacity(0.1),
                            child: Icon(
                              _getAppIcon(app.category),
                              color: app.isBlocked ? AppColors.primary : Colors.grey,
                            ),
                          ),
                          title: Text(
                            app.appName,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: app.isBlocked ? null : Colors.grey,
                            ),
                          ),
                          subtitle: Text(
                            '${app.category} • Package: ${app.packageName}',
                            style: const TextStyle(fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Switch(
                            value: app.isBlocked,
                            activeColor: AppColors.primary,
                            onChanged: (_) {
                              provider.toggleAppBlock(app.packageName);
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildRuleChip(
    BuildContext context, {
    required RuleType ruleType,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final provider = Provider.of<AppBlockerProvider>(context);
    final isSelected = provider.activeRuleType == ruleType;

    return Padding(
      padding: const EdgeInsets.only(right: 10.0),
      child: InkWell(
        onTap: () => provider.setActiveRule(ruleType),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 140,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected ? AppColors.primary : Colors.grey.shade300,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                color: isSelected ? Colors.white : AppColors.primary,
                size: 22,
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isSelected ? Colors.white : null,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 10,
                  color: isSelected ? Colors.white70 : Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPauseOptionTile(
    BuildContext context, {
    required PauseType type,
    required String title,
    required String desc,
    required IconData icon,
  }) {
    final provider = Provider.of<AppBlockerProvider>(context);
    final isSelected = provider.selectedPauseType == type;

    return Expanded(
      child: InkWell(
        onTap: () => provider.setPauseType(type),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF1E2836) : Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? const Color(0xFFFFD580) : Colors.grey.shade300,
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, color: isSelected ? const Color(0xFFFFD580) : Colors.grey, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: isSelected ? Colors.white : null,
                      ),
                    ),
                    Text(
                      desc,
                      style: TextStyle(fontSize: 10, color: isSelected ? Colors.white70 : Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _getAppIcon(String category) {
    switch (category.toLowerCase()) {
      case 'social':
        return Icons.people;
      case 'entertainment':
        return Icons.movie;
      case 'games':
        return Icons.sports_esports;
      default:
        return Icons.apps;
    }
  }
}
