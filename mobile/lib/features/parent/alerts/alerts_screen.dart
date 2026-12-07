import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/date_formatter.dart';
import '../../../providers/alert_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/child_provider.dart';
import '../../shared/widgets/empty_state_view.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final childProv = Provider.of<ChildProvider>(context, listen: false);
      final childId = childProv.selectedChild?.id;
      Provider.of<AlertProvider>(context, listen: false).fetchAlerts(childId: childId);
    });
  }

  Future<void> _handleSignOutDecision(
    BuildContext context,
    String childId,
    String alertId,
    bool approve,
  ) async {
    final authProv = Provider.of<AuthProvider>(context, listen: false);
    final alertProv = Provider.of<AlertProvider>(context, listen: false);

    final res = await authProv.approveChildLogout(childId, approve: approve);
    if (!context.mounted) return;

    if (res != null && res['success'] == true) {
      await alertProv.markAsRead(alertId);
      if (!context.mounted) return;
      if (approve) {
        final code = res['approvalCode']?.toString() ?? '';
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.verified_user, color: AppColors.success),
                SizedBox(width: 8),
                Text('Sign-Out Approved'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'A one-time authorization code has been sent to the child\'s device and is valid for 10 minutes:',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.primary),
                  ),
                  child: Text(
                    code,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 6,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Child sign-out request denied.'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(authProv.errorMessage ?? 'Failed to process sign-out request.'),
          backgroundColor: AppColors.critical,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final alertProvider = Provider.of<AlertProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Safety Alerts & Notifications'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              final childProv = Provider.of<ChildProvider>(context, listen: false);
              alertProvider.fetchAlerts(childId: childProv.selectedChild?.id);
            },
          ),
        ],
      ),
      body: alertProvider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : alertProvider.alerts.isEmpty
              ? EmptyStateView(
                  title: 'No Alerts Recorded',
                  message: 'Your family safety log is clean. System notifications will appear here.',
                  icon: Icons.notifications_off_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: alertProvider.alerts.length,
                  itemBuilder: (context, index) {
                    final alert = alertProvider.alerts[index];
                    final isCritical = alert.severity == 'critical';

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      color: alert.isRead
                          ? null
                          : (isCritical
                              ? AppColors.critical.withOpacity(0.12)
                              : AppColors.primary.withOpacity(0.08)),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isCritical
                              ? AppColors.critical
                              : alert.severity == 'high'
                                  ? AppColors.warning
                                  : AppColors.info,
                          child: Icon(
                            alert.type == 'tamper_attempt' || alert.type == 'signout_denied'
                                ? Icons.gpp_maybe
                                : alert.type == 'signout_request'
                                    ? Icons.logout
                                    : isCritical
                                        ? Icons.warning_amber
                                        : alert.type.contains('geofence')
                                            ? Icons.location_on
                                            : Icons.info_outline,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          alert.title,
                          style: TextStyle(
                            fontWeight: alert.isRead ? FontWeight.normal : FontWeight.bold,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(alert.message),
                            const SizedBox(height: 4),
                            Text(
                              DateFormatter.formatShortDateTime(alert.createdAt),
                              style: const TextStyle(fontSize: 10, color: Colors.grey),
                            ),
                            if (alert.type == 'signout_request' && !alert.isRead) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.success,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    onPressed: () => _handleSignOutDecision(
                                      context,
                                      alert.childId,
                                      alert.id,
                                      true,
                                    ),
                                    icon: const Icon(Icons.check, size: 15),
                                    label: const Text('Approve', style: TextStyle(fontSize: 12)),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.critical,
                                      side: const BorderSide(color: AppColors.critical),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      minimumSize: const Size(0, 32),
                                    ),
                                    onPressed: () => _handleSignOutDecision(
                                      context,
                                      alert.childId,
                                      alert.id,
                                      false,
                                    ),
                                    icon: const Icon(Icons.close, size: 15),
                                    label: const Text('Deny', style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                        trailing: alert.isRead
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.mark_email_read, size: 20),
                                onPressed: () => alertProvider.markAsRead(alert.id),
                              ),
                      ),
                    );
                  },
                ),
    );
  }
}
