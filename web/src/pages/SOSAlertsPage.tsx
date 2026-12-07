import React, { useState, useEffect, useCallback } from 'react';
import { alertApi, normalizeAlert } from '../api/alertApi';
import { authApi } from '../api/authApi';
import { socketService } from '../services/socketService';
import { Alert } from '../types';
import { Card } from '../components/common/Card';
import { Badge } from '../components/common/Badge';
import { Button } from '../components/common/Button';
import { Modal } from '../components/common/Modal';
import { LoadingSpinner } from '../components/common/LoadingSpinner';
import { EmptyState } from '../components/common/EmptyState';
import {
  AlertTriangle,
  Bell,
  Check,
  X,
  ShieldAlert,
  LogOut,
  Ban,
  Copy,
  RefreshCw,
  Radio,
} from 'lucide-react';

export const SOSAlertsPage: React.FC = () => {
  const [alerts, setAlerts] = useState<Alert[]>([]);
  const [isLoading, setIsLoading] = useState<boolean>(true);
  const [processingAlertId, setProcessingAlertId] = useState<string | null>(null);
  const [statusBanner, setStatusBanner] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  // Sign-out Approval Code Modal
  const [approvalModal, setApprovalModal] = useState<{
    code: string;
    expiresAt?: string;
  } | null>(null);
  const [copiedCode, setCopiedCode] = useState<boolean>(false);

  const loadAlertsData = useCallback(async () => {
    setIsLoading(true);
    try {
      const fetchedAlerts = await alertApi.getAlerts();
      setAlerts(fetchedAlerts);
    } catch {
      // Ignore
    } finally {
      setIsLoading(false);
    }
  }, []);

  useEffect(() => {
    loadAlertsData();
  }, [loadAlertsData]);

  // Real-time Socket.IO subscription for incoming alerts (SOS, tamper attempts, sign-out requests)
  useEffect(() => {
    const unsubNew = socketService.on('alert:new', (raw: any) => {
      if (!raw) return;
      const normalized = normalizeAlert(raw);
      setAlerts((prev) => {
        const exists = prev.some((a) => (a.id || a._id) === (normalized.id || normalized._id));
        if (exists) return prev;
        return [normalized, ...prev];
      });
    });

    const unsubUpdated = socketService.on('alert:updated', (raw: any) => {
      if (!raw) return;
      const normalized = normalizeAlert(raw);
      const targetId = normalized.id || normalized._id;
      setAlerts((prev) =>
        prev.map((a) => ((a.id || a._id) === targetId ? { ...a, ...normalized } : a))
      );
    });

    return () => {
      unsubNew();
      unsubUpdated();
    };
  }, []);

  const handleMarkRead = async (alertId: string) => {
    try {
      await alertApi.markAsRead(alertId);
      setAlerts((prev) =>
        prev.map((a) => ((a.id || a._id) === alertId ? { ...a, isRead: true } : a))
      );
    } catch {
      // Ignore
    }
  };

  const handleSignOutDecision = async (alert: Alert, approve: boolean) => {
    const alertId = alert.id || alert._id;
    if (!alert.childId) {
      setStatusBanner({ type: 'error', text: 'Missing child ID on sign-out request alert.' });
      return;
    }

    setProcessingAlertId(alertId);
    setStatusBanner(null);
    try {
      const res = await authApi.approveChildLogout(alert.childId, approve);
      await handleMarkRead(alertId);

      if (approve && res.approvalCode) {
        setCopiedCode(false);
        setApprovalModal({
          code: res.approvalCode,
          expiresAt: res.expiresAt,
        });
        setStatusBanner({
          type: 'success',
          text: 'Child sign-out approved. One-time code sent to the child device.',
        });
      } else if (!approve) {
        setStatusBanner({
          type: 'success',
          text: 'Child sign-out request denied. Protection remains locked.',
        });
      }
    } catch (err: unknown) {
      setStatusBanner({
        type: 'error',
        text: err instanceof Error ? err.message : 'Failed to process sign-out request.',
      });
    } finally {
      setProcessingAlertId(null);
    }
  };

  const handleCopyApprovalCode = () => {
    if (!approvalModal?.code) return;
    navigator.clipboard.writeText(approvalModal.code);
    setCopiedCode(true);
    setTimeout(() => setCopiedCode(false), 2000);
  };

  if (isLoading) {
    return <LoadingSpinner label="Loading GuardianX Emergency SOS & Alerts..." />;
  }

  return (
    <div className="space-y-8 pb-12">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl sm:text-3xl font-black text-slate-900">SOS Panic, Tamper & Safety Alerts</h1>
          <p className="text-xs sm:text-sm text-slate-600 mt-1">
            Real-time emergency alerts, anti-tamper blocks, and child sign-out permission requests
          </p>
        </div>

        <div className="flex items-center gap-3">
          <span className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full bg-emerald-50 border border-emerald-200 text-emerald-700 text-xs font-bold">
            <Radio className="w-3.5 h-3.5 animate-pulse" />
            Live Sync
          </span>
          <Button
            variant="outline"
            size="sm"
            icon={<RefreshCw className="w-4 h-4" />}
            onClick={loadAlertsData}
          >
            Refresh
          </Button>
        </div>
      </div>

      {statusBanner && (
        <div
          className={`p-3.5 rounded-2xl border text-xs font-semibold ${
            statusBanner.type === 'success'
              ? 'bg-emerald-50 border-emerald-200 text-emerald-800'
              : 'bg-rose-50 border-rose-200 text-rose-800'
          }`}
        >
          {statusBanner.text}
        </div>
      )}

      {alerts.length === 0 ? (
        <EmptyState
          title="All Clear — No Active Alerts"
          description="Your family accounts currently have no emergency SOS triggers, tamper attempts, or pending sign-out requests."
        />
      ) : (
        <div className="space-y-3">
          {alerts.map((alert) => {
            const aId = alert.id || alert._id;
            const isTamper = alert.type === 'tamper_attempt' || alert.type === 'signout_denied';
            const isSignOutReq = alert.type === 'signout_request';
            const isBlockedApp = alert.type === 'app_blocked';
            const isCritical = alert.type === 'sos' || alert.severity === 'critical' || isTamper;
            const isBusy = processingAlertId === aId;

            return (
              <Card
                key={aId}
                className={`hover:border-slate-300 ${!alert.isRead && isCritical ? 'border-rose-300 bg-rose-50/30' : ''}`}
              >
                <div className="flex flex-col sm:flex-row sm:items-start justify-between gap-4">
                  <div className="flex items-start gap-3.5">
                    <div
                      className={`p-3 rounded-2xl border shrink-0 ${
                        isCritical
                          ? 'bg-rose-50 text-rose-600 border-rose-200'
                          : alert.severity === 'high' || isSignOutReq
                          ? 'bg-amber-50 text-amber-600 border-amber-200'
                          : 'bg-sky-50 text-sky-600 border-sky-200'
                      }`}
                    >
                      {alert.type === 'sos' ? (
                        <AlertTriangle className="w-6 h-6 animate-pulse" />
                      ) : isTamper ? (
                        <ShieldAlert className="w-6 h-6" />
                      ) : isSignOutReq ? (
                        <LogOut className="w-6 h-6" />
                      ) : isBlockedApp ? (
                        <Ban className="w-6 h-6" />
                      ) : (
                        <Bell className="w-6 h-6" />
                      )}
                    </div>

                    <div>
                      <div className="flex items-center gap-2 flex-wrap">
                        <h3 className="font-bold text-slate-900 text-base">{alert.title}</h3>
                        <Badge
                          variant={
                            isCritical
                              ? 'danger'
                              : alert.severity === 'high' || isSignOutReq
                              ? 'warning'
                              : 'info'
                          }
                          size="sm"
                        >
                          {alert.type.replace(/_/g, ' ').toUpperCase()}
                        </Badge>
                      </div>
                      <p className="text-xs text-slate-600 mt-1">{alert.message}</p>
                      <div className="text-[11px] text-slate-500 mt-2 flex items-center gap-2">
                        <span>{new Date(alert.timestamp).toLocaleString()}</span>
                        {alert.childName && <span>• Child: {alert.childName}</span>}
                      </div>

                      {isSignOutReq && !alert.isRead && alert.childId && (
                        <div className="flex items-center gap-2 mt-3">
                          <Button
                            variant="primary"
                            size="sm"
                            isLoading={isBusy}
                            icon={<Check className="w-4 h-4" />}
                            onClick={() => handleSignOutDecision(alert, true)}
                          >
                            Approve Sign-Out
                          </Button>
                          <Button
                            variant="danger"
                            size="sm"
                            disabled={isBusy}
                            icon={<X className="w-4 h-4" />}
                            onClick={() => handleSignOutDecision(alert, false)}
                          >
                            Deny
                          </Button>
                        </div>
                      )}
                    </div>
                  </div>

                  <div className="flex items-center gap-2 shrink-0 self-end sm:self-start">
                    {!alert.isRead && (
                      <Button
                        variant="ghost"
                        size="sm"
                        icon={<Check className="w-4 h-4" />}
                        onClick={() => handleMarkRead(aId)}
                      >
                        Mark Read
                      </Button>
                    )}
                  </div>
                </div>
              </Card>
            );
          })}
        </div>
      )}

      {/* One-Time Sign-Out Approval Code Modal */}
      <Modal
        isOpen={!!approvalModal}
        onClose={() => setApprovalModal(null)}
        title="Child Sign-Out Approved"
        maxWidth="md"
      >
        {approvalModal && (
          <div className="space-y-5 text-center">
            <p className="text-xs text-slate-600">
              A single-use 6-digit approval code has been sent in real time to the child&apos;s device and is valid for 10 minutes:
            </p>
            <div className="bg-teal-50 border-2 border-teal-500 rounded-2xl p-4 flex items-center justify-center gap-4">
              <span className="font-mono text-3xl font-black text-teal-700 tracking-widest">
                {approvalModal.code}
              </span>
              <button
                onClick={handleCopyApprovalCode}
                className="p-2 bg-teal-600 hover:bg-teal-700 text-white rounded-xl transition-colors cursor-pointer"
                title="Copy Approval Code"
              >
                {copiedCode ? <Check className="w-5 h-5 text-emerald-300" /> : <Copy className="w-5 h-5" />}
              </button>
            </div>
            {approvalModal.expiresAt && (
              <p className="text-xs text-slate-500">
                Expires at{' '}
                {new Date(approvalModal.expiresAt).toLocaleTimeString([], {
                  hour: '2-digit',
                  minute: '2-digit',
                })}
              </p>
            )}
            <Button variant="outline" className="w-full" onClick={() => setApprovalModal(null)}>
              Done
            </Button>
          </div>
        )}
      </Modal>
    </div>
  );
};
