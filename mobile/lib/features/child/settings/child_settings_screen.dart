import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/app_blocker_service.dart';
import '../../../core/services/usage_stats_service.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/theme_provider.dart';
import '../../auth/screens/login_screen.dart';
import '../../shared/widgets/status_badge.dart';

class ChildSettingsScreen extends StatefulWidget {
  const ChildSettingsScreen({super.key});

  @override
  State<ChildSettingsScreen> createState() => _ChildSettingsScreenState();
}

class _ChildSettingsScreenState extends State<ChildSettingsScreen> with WidgetsBindingObserver {
  final AppBlockerNativeService _blockerService = AppBlockerNativeService();

  bool _isAccessibilityEnabled = false;
  bool _isDeviceAdminActive = false;
  bool _isBatteryOptimizedIgnored = false;
  bool _isMaintenanceUnlocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshProtectionStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshProtectionStatus();
      if (mounted) {
        Provider.of<AuthProvider>(context, listen: false).flushPendingTamperEvents();
      }
    }
  }

  Future<void> _refreshProtectionStatus() async {
    if (!AppBlockerNativeService.isPlatformSupported) return;
    final accessibility = await _blockerService.isAccessibilityServiceEnabled();
    final deviceAdmin = await _blockerService.isDeviceAdminActive();
    final batteryIgnored = await _blockerService.isBatteryOptimizationIgnored();
    final maintenance = await _blockerService.isMaintenanceUnlocked();
    if (!mounted) return;
    setState(() {
      _isAccessibilityEnabled = accessibility;
      _isDeviceAdminActive = deviceAdmin;
      _isBatteryOptimizedIgnored = batteryIgnored;
      _isMaintenanceUnlocked = maintenance;
    });
  }

  Future<void> _showParentMaintenanceDialog() async {
    final passwordController = TextEditingController();
    bool isSubmitting = false;
    String? errorText;

    await showDialog(
      context: context,
      barrierDismissible: !isSubmitting,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.admin_panel_settings, color: AppColors.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Parent Maintenance Mode',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Enter the parent account password to temporarily unlock System Settings (5 minutes) for maintenance or Device Admin changes.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: passwordController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Parent Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  border: const OutlineInputBorder(),
                  errorText: errorText,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final pwd = passwordController.text.trim();
                      if (pwd.isEmpty) {
                        setDialogState(() => errorText = 'Please enter parent password.');
                        return;
                      }
                      setDialogState(() {
                        isSubmitting = true;
                        errorText = null;
                      });
                      final authProvider = Provider.of<AuthProvider>(context, listen: false);
                      final ok = await authProvider.verifyParentForMaintenance(pwd);
                      if (!ctx.mounted) return;
                      if (ok) {
                        Navigator.pop(ctx);
                        await _refreshProtectionStatus();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Parent Maintenance Mode unlocked for 5 minutes.'),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      } else {
                        setDialogState(() {
                          isSubmitting = false;
                          errorText = authProvider.errorMessage ?? 'Invalid parent password.';
                        });
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Unlock 5 Min'),
            ),
          ],
        ),
      ),
    );
    passwordController.dispose();
  }

  Future<void> _showParentSignOutDialog() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final passwordController = TextEditingController();
    final codeController = TextEditingController(
      text: authProvider.pendingApprovalCode ?? '',
    );
    bool useApprovalCode = authProvider.pendingApprovalCode != null;
    bool isSubmitting = false;
    bool isRequesting = false;
    String? errorText;
    String? infoMessage = authProvider.signOutApprovalMessage;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final liveAuth = Provider.of<AuthProvider>(ctx);
          if (liveAuth.pendingApprovalCode != null &&
              liveAuth.pendingApprovalCode!.isNotEmpty &&
              codeController.text.isEmpty) {
            codeController.text = liveAuth.pendingApprovalCode!;
            useApprovalCode = true;
            infoMessage = liveAuth.signOutApprovalMessage ?? 'Parent approved signing out!';
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.lock, color: AppColors.critical),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Parent Permission Required',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Child devices cannot sign out without parent authorization. Ask your parent to enter their password or send you an approval code.',
                    style: TextStyle(fontSize: 12.5, height: 1.35),
                  ),
                  const SizedBox(height: 12),
                  if (infoMessage != null && infoMessage!.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: liveAuth.pendingApprovalCode != null
                            ? Colors.green.shade50
                            : Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: liveAuth.pendingApprovalCode != null
                              ? Colors.green.shade300
                              : Colors.blue.shade300,
                        ),
                      ),
                      child: Text(
                        infoMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: liveAuth.pendingApprovalCode != null
                              ? Colors.green.shade900
                              : Colors.blue.shade900,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Parent Password', style: TextStyle(fontSize: 11)),
                        icon: Icon(Icons.password, size: 16),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Approval Code', style: TextStyle(fontSize: 11)),
                        icon: Icon(Icons.pin, size: 16),
                      ),
                    ],
                    selected: {useApprovalCode},
                    onSelectionChanged: (val) {
                      setDialogState(() {
                        useApprovalCode = val.first;
                        errorText = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  if (!useApprovalCode)
                    TextField(
                      controller: passwordController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'Parent Account Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        errorText: errorText,
                      ),
                    )
                  else
                    TextField(
                      controller: codeController,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: InputDecoration(
                        labelText: '6-Digit Parent Approval Code',
                        prefixIcon: const Icon(Icons.verified_user_outlined),
                        border: const OutlineInputBorder(),
                        errorText: errorText,
                      ),
                    ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: isRequesting || isSubmitting
                          ? null
                          : () async {
                              setDialogState(() {
                                isRequesting = true;
                                errorText = null;
                              });
                              final sent = await authProvider.requestChildLogoutApproval();
                              if (!ctx.mounted) return;
                              setDialogState(() {
                                isRequesting = false;
                                if (sent) {
                                  infoMessage =
                                      'Approval request sent to your parent. Once approved, tap Verify & Sign Out.';
                                  useApprovalCode = true;
                                } else {
                                  errorText = authProvider.errorMessage ??
                                      'Could not send request to parent.';
                                }
                              });
                            },
                      icon: isRequesting
                          ? const SizedBox(
                              height: 14,
                              width: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.notifications_active_outlined, size: 18),
                      label: const Text('Ask Parent for Permission'),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.critical,
                  foregroundColor: Colors.white,
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final pwd = passwordController.text.trim();
                        final code = codeController.text.trim();
                        if (!useApprovalCode && pwd.isEmpty) {
                          setDialogState(() => errorText = 'Enter parent password.');
                          return;
                        }
                        if (useApprovalCode && code.length < 6) {
                          setDialogState(() => errorText = 'Enter the 6-digit approval code.');
                          return;
                        }

                        setDialogState(() {
                          isSubmitting = true;
                          errorText = null;
                        });

                        final success = await authProvider.authorizeChildLogout(
                          parentPassword: useApprovalCode ? null : pwd,
                          approvalCode: useApprovalCode ? code : null,
                        );

                        if (!ctx.mounted) return;
                        if (success) {
                          Navigator.pop(ctx);
                          if (mounted) {
                            Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(builder: (_) => const LoginScreen()),
                              (route) => false,
                            );
                          }
                        } else {
                          setDialogState(() {
                            isSubmitting = false;
                            errorText = authProvider.errorMessage ??
                                'Invalid parent authorization. Parent has been notified.';
                          });
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Verify & Sign Out'),
              ),
            ],
          );
        },
      ),
    );

    passwordController.dispose();
    codeController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final themeProvider = Provider.of<ThemeProvider>(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Device Settings & Privacy')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Device Info Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: AppColors.secondary.withOpacity(0.2),
                    child: const Icon(Icons.phone_android, color: AppColors.secondary),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          authProvider.currentUser?.name ?? 'Child Device',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          'Protected by GuardianX Family Policy',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Transparent Privacy Notice Card
          Card(
            color: AppColors.primary.withOpacity(0.08),
            child: const Padding(
              padding: EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.privacy_tip_outlined, color: AppColors.primary),
                      SizedBox(width: 8),
                      Text(
                        'Transparent Safety Disclosure',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    'GuardianX is configured by your parents to share location and app usage durations for your safety. GuardianX NEVER reads private messages, records audio/video covertly, or captures passwords.',
                    style: TextStyle(fontSize: 12, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Anti-Force-Stop & Tamper Protection Card (Android)
          if (AppBlockerNativeService.isPlatformSupported) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Row(
                            children: [
                              Icon(Icons.shield_outlined, color: AppColors.primary),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Anti-Force-Stop & Tamper Lock',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                        ),
                        StatusBadge(
                          label: (_isAccessibilityEnabled && _isDeviceAdminActive)
                              ? 'Secured'
                              : 'Setup Needed',
                          isSuccess: _isAccessibilityEnabled && _isDeviceAdminActive,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Prevents force-stopping, clearing data, or uninstalling GuardianX to bypass parent-blocked apps.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const Divider(height: 20),
                    _buildProtectionTile(
                      icon: Icons.gpp_good_outlined,
                      title: 'Anti-Force-Stop Guard',
                      subtitle: 'Blocks Force Stop & App Info tampering in Settings',
                      isActive: _isAccessibilityEnabled,
                      onEnable: () async {
                        await _blockerService.openAccessibilitySettings();
                      },
                    ),
                    const SizedBox(height: 10),
                    _buildProtectionTile(
                      icon: Icons.admin_panel_settings_outlined,
                      title: 'Uninstall Protection (Device Admin)',
                      subtitle: 'Prevents unauthorized app removal',
                      isActive: _isDeviceAdminActive,
                      onEnable: () async {
                        await _blockerService.requestDeviceAdmin();
                      },
                    ),
                    const SizedBox(height: 10),
                    _buildProtectionTile(
                      icon: Icons.battery_saver_outlined,
                      title: 'Background Protection Survival',
                      subtitle: 'Exempts GuardianX from OS battery killing',
                      isActive: _isBatteryOptimizedIgnored,
                      onEnable: () async {
                        await _blockerService.requestIgnoreBatteryOptimizations();
                      },
                    ),
                    const Divider(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _showParentMaintenanceDialog,
                        icon: Icon(
                          _isMaintenanceUnlocked ? Icons.lock_open : Icons.lock_clock,
                          size: 18,
                          color: _isMaintenanceUnlocked ? AppColors.success : AppColors.primary,
                        ),
                        label: Text(
                          _isMaintenanceUnlocked
                              ? 'Parent Maintenance Unlocked (Active)'
                              : 'Parent Maintenance Mode (Unlock Settings)',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Platform Permissions & Access Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.security, color: AppColors.secondary),
                      const SizedBox(width: 8),
                      Text(
                        UsageStatsService.isPlatformSupported
                            ? 'Android Permissions & Access'
                            : 'Platform Permissions & Privacy',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    UsageStatsService.isPlatformSupported
                        ? 'To enable accurate screen time tracking and safe zone alerts, grant Location and App Usage permissions in System Settings.'
                        : 'GuardianX monitors real-time location, safe zone geofences, and SOS distress alerts on iOS devices.',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  if (UsageStatsService.isPlatformSupported) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final service = UsageStatsService();
                        final success = await service.openUsageSettings();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(success
                                  ? 'Opening System Usage Access settings...'
                                  : 'Could not open settings automatically.'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.settings_applications),
                      label: const Text('Grant App Usage Access in Settings'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // App Theme Selector (Device Default / Light / Dark)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.brightness_6_outlined, color: AppColors.primary),
                      SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('App Theme', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                          Text(
                            'Follows your device theme by default',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment<ThemeMode>(
                          value: ThemeMode.system,
                          label: Text('System'),
                          icon: Icon(Icons.phone_android, size: 16),
                        ),
                        ButtonSegment<ThemeMode>(
                          value: ThemeMode.light,
                          label: Text('Light'),
                          icon: Icon(Icons.light_mode_outlined, size: 16),
                        ),
                        ButtonSegment<ThemeMode>(
                          value: ThemeMode.dark,
                          label: Text('Dark'),
                          icon: Icon(Icons.dark_mode_outlined, size: 16),
                        ),
                      ],
                      selected: {themeProvider.themeMode},
                      onSelectionChanged: (selection) {
                        themeProvider.setThemeMode(selection.first);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Parent-Gated Sign Out Button
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.critical,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: _showParentSignOutDialog,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Unlink / Sign Out (Parent Permission Required)'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Signing out requires parent password verification or remote approval from your parent\'s GuardianX app.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildProtectionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool isActive,
    required VoidCallback onEnable,
  }) {
    return Row(
      children: [
        Icon(icon, color: isActive ? AppColors.success : Colors.orange.shade700, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.grey)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (isActive)
          const StatusBadge(label: 'Active', isSuccess: true)
        else
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(68, 32),
            ),
            onPressed: onEnable,
            child: const Text('Enable', style: TextStyle(fontSize: 12)),
          ),
      ],
    );
  }
}
