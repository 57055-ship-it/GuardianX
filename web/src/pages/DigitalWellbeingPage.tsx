import React, { useState, useEffect, useCallback } from 'react';
import { childrenApi } from '../api/childrenApi';
import { usageApi } from '../api/usageApi';
import { socketService } from '../services/socketService';
import { ChildProfile, AppUsageItem, BlockedAppEntry } from '../types';
import { Card } from '../components/common/Card';
import { Badge } from '../components/common/Badge';
import { Button } from '../components/common/Button';
import { LoadingSpinner } from '../components/common/LoadingSpinner';
import { EmptyState } from '../components/common/EmptyState';
import { Smartphone, Clock, ShieldAlert, Ban, LockOpen, RefreshCw } from 'lucide-react';
import { BarChart, Bar, XAxis, YAxis, Tooltip, ResponsiveContainer, Cell } from 'recharts';

export const DigitalWellbeingPage: React.FC = () => {
  const [childrenList, setChildrenList] = useState<ChildProfile[]>([]);
  const [selectedChildId, setSelectedChildId] = useState<string>('');
  const [screenTimeMinutes, setScreenTimeMinutes] = useState<number>(0);
  const [appUsage, setAppUsage] = useState<AppUsageItem[]>([]);
  const [blockedApps, setBlockedApps] = useState<BlockedAppEntry[]>([]);
  const [isIOSUnavailable, setIsIOSUnavailable] = useState<boolean>(false);
  const [isLoading, setIsLoading] = useState<boolean>(true);
  const [filterMode, setFilterMode] = useState<'all' | 'blocked'>('all');
  const [togglingPkg, setTogglingPkg] = useState<string | null>(null);
  const [statusMessage, setStatusMessage] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const loadChildUsage = useCallback(async (childId: string) => {
    try {
      const [st, usage, blocked] = await Promise.all([
        usageApi.getScreenTime(childId),
        usageApi.getAppUsage(childId),
        usageApi.getBlockedApps(childId),
      ]);
      setScreenTimeMinutes(st.totalScreenTimeMinutes);
      setAppUsage(usage.appUsage);
      setBlockedApps(blocked);
      setIsIOSUnavailable(usage.isIOSUnavailable || false);
    } catch {
      // Ignore transient load error
    }
  }, []);

  const loadData = useCallback(async () => {
    setIsLoading(true);
    try {
      const fetchedChildren = await childrenApi.getChildren();
      setChildrenList(fetchedChildren);

      if (fetchedChildren.length > 0) {
        const firstId = fetchedChildren[0].id || fetchedChildren[0]._id;
        setSelectedChildId(firstId);
        await loadChildUsage(firstId);
      }
    } catch {
      // Ignore
    } finally {
      setIsLoading(false);
    }
  }, [loadChildUsage]);

  useEffect(() => {
    loadData();
  }, [loadData]);

  // Real-time Socket.IO sync when blocked apps change from another parent device
  useEffect(() => {
    if (!selectedChildId) return;
    const unsubscribe = socketService.on('usage:blocked-apps-updated', (payload: any) => {
      if (!payload) return;
      if (payload.childId && payload.childId !== selectedChildId) return;
      if (Array.isArray(payload.blockedApps)) {
        setBlockedApps(
          payload.blockedApps
            .filter((b: any) => b && b.packageName)
            .map((b: any) => ({
              packageName: String(b.packageName),
              appName: String(b.appName || b.packageName),
              blockedAt: b.blockedAt,
            }))
        );
      } else {
        loadChildUsage(selectedChildId);
      }
    });
    return unsubscribe;
  }, [selectedChildId, loadChildUsage]);

  const handleSelectChild = (childId: string) => {
    setSelectedChildId(childId);
    setStatusMessage(null);
    loadChildUsage(childId);
  };

  const handleToggleBlock = async (app: AppUsageItem, shouldBlock: boolean) => {
    if (!selectedChildId || !app.packageName) return;
    setTogglingPkg(app.packageName);
    setStatusMessage(null);
    try {
      const res = await usageApi.toggleBlockApp({
        childId: selectedChildId,
        packageName: app.packageName,
        appName: app.appName,
        isBlocked: shouldBlock,
      });
      if (res.success) {
        setBlockedApps(res.blockedApps);
        setAppUsage((prev) =>
          prev.map((item) =>
            item.packageName === app.packageName ? { ...item, isBlocked: shouldBlock } : item
          )
        );
        setStatusMessage({
          type: 'success',
          text: shouldBlock
            ? `${app.appName} has been blocked on the child's device.`
            : `${app.appName} has been unblocked.`,
        });
      }
    } catch (err: unknown) {
      setStatusMessage({
        type: 'error',
        text: err instanceof Error ? err.message : 'Failed to update app block status.',
      });
    } finally {
      setTogglingPkg(null);
    }
  };

  if (isLoading) {
    return <LoadingSpinner label="Loading Digital Wellbeing Statistics..." />;
  }

  const blockedSet = new Set(blockedApps.map((b) => b.packageName));

  // Merge blocked apps that have zero usage today so parents can still unblock them
  const combinedApps: AppUsageItem[] = appUsage.map((u) => ({
    ...u,
    isBlocked: Boolean(u.isBlocked || (u.packageName && blockedSet.has(u.packageName))),
  }));
  const existingPkgs = new Set(combinedApps.map((u) => u.packageName).filter(Boolean));
  for (const b of blockedApps) {
    if (!existingPkgs.has(b.packageName)) {
      combinedApps.push({
        appName: b.appName || b.packageName,
        packageName: b.packageName,
        durationMinutes: 0,
        sessionCount: 0,
        isBlocked: true,
      });
    }
  }

  const blockedOnlyList = combinedApps.filter((a) => a.isBlocked);
  const displayedApps = filterMode === 'blocked' ? blockedOnlyList : combinedApps;

  const chartColors = ['#6366f1', '#10b981', '#f59e0b', '#ec4899', '#8b5cf6', '#3b82f6'];

  return (
    <div className="space-y-8 pb-12">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl sm:text-3xl font-black text-slate-900">Digital Wellbeing & App Blocking</h1>
          <p className="text-xs sm:text-sm text-slate-600 mt-1">
            Monitor screen time usage and remotely block or unblock apps in real time
          </p>
        </div>

        {selectedChildId && (
          <Button
            variant="outline"
            size="sm"
            icon={<RefreshCw className="w-4 h-4" />}
            onClick={() => loadChildUsage(selectedChildId)}
          >
            Refresh
          </Button>
        )}
      </div>

      {childrenList.length > 0 && (
        <div className="flex items-center gap-3 overflow-x-auto pb-2">
          {childrenList.map((c) => {
            const cId = c.id || c._id;
            const isSelected = cId === selectedChildId;
            return (
              <button
                key={cId}
                onClick={() => handleSelectChild(cId)}
                className={`px-4 py-2.5 rounded-xl text-xs font-bold transition-all cursor-pointer flex items-center gap-2 ${
                  isSelected
                    ? 'bg-teal-600 text-white shadow-md shadow-teal-600/20'
                    : 'bg-white border border-slate-200 text-slate-600 hover:text-slate-900'
                }`}
              >
                <Smartphone className="w-4 h-4" />
                <span>{c.name}</span>
              </button>
            );
          })}
        </div>
      )}

      {statusMessage && (
        <div
          className={`p-3.5 rounded-2xl border text-xs font-semibold ${
            statusMessage.type === 'success'
              ? 'bg-emerald-50 border-emerald-200 text-emerald-800'
              : 'bg-rose-50 border-rose-200 text-rose-800'
          }`}
        >
          {statusMessage.text}
        </div>
      )}

      {childrenList.length === 0 ? (
        <EmptyState
          title="No Children Profiles Found"
          description="Add a child profile to view screen time and manage remote app restrictions."
        />
      ) : (
        <div className="space-y-6">
          <Card title="Today's Screen Time Summary">
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div className="p-5 bg-slate-50 rounded-2xl border border-slate-200 flex items-center justify-between">
                <div>
                  <span className="text-xs text-slate-600 font-semibold uppercase">Total Active Screen Time</span>
                  <div className="text-2xl sm:text-3xl font-black text-slate-900 mt-1">
                    {Math.floor(screenTimeMinutes / 60)}h {screenTimeMinutes % 60}m
                  </div>
                </div>
                <div className="p-3 bg-teal-50 text-teal-600 border border-teal-200 rounded-xl">
                  <Clock className="w-7 h-7" />
                </div>
              </div>

              <div className="p-5 bg-rose-50/70 rounded-2xl border border-rose-200 flex items-center justify-between">
                <div>
                  <span className="text-xs text-rose-700 font-semibold uppercase">Blocked Apps</span>
                  <div className="text-2xl sm:text-3xl font-black text-rose-900 mt-1">
                    {blockedOnlyList.length} Restricted
                  </div>
                </div>
                <div className="p-3 bg-rose-100 text-rose-600 border border-rose-200 rounded-xl">
                  <Ban className="w-7 h-7" />
                </div>
              </div>
            </div>
          </Card>

          <Card title="App Usage & Remote Blocking Controls">
            <div className="flex items-center justify-between gap-3 mb-5 flex-wrap">
              <div className="inline-flex rounded-xl border border-slate-200 bg-slate-50 p-1">
                <button
                  onClick={() => setFilterMode('all')}
                  className={`px-3.5 py-1.5 rounded-lg text-xs font-bold transition-all cursor-pointer ${
                    filterMode === 'all'
                      ? 'bg-white text-slate-900 shadow-sm'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  All Apps ({combinedApps.length})
                </button>
                <button
                  onClick={() => setFilterMode('blocked')}
                  className={`px-3.5 py-1.5 rounded-lg text-xs font-bold transition-all cursor-pointer ${
                    filterMode === 'blocked'
                      ? 'bg-rose-600 text-white shadow-sm'
                      : 'text-slate-600 hover:text-slate-900'
                  }`}
                >
                  Blocked ({blockedOnlyList.length})
                </button>
              </div>
              <span className="text-[11px] text-slate-500">
                Changes sync instantly to the child&apos;s Android device via Socket.IO
              </span>
            </div>

            {isIOSUnavailable && combinedApps.length === 0 ? (
              <div className="p-8 text-center bg-slate-50 border border-slate-200 rounded-2xl">
                <ShieldAlert className="w-10 h-10 text-amber-500 mx-auto mb-3" />
                <h4 className="font-bold text-slate-900 text-sm">App Usage Unavailable on iOS</h4>
                <p className="text-xs text-slate-600 max-w-md mx-auto mt-1">
                  Apple iOS restricts third-party access to detailed app package telemetry. Overall screen time tracking remains active.
                </p>
              </div>
            ) : displayedApps.length === 0 ? (
              <div className="py-8 text-center text-xs text-slate-500">
                {filterMode === 'blocked'
                  ? 'No apps are currently blocked for this child.'
                  : 'No app usage data reported for today yet.'}
              </div>
            ) : (
              <div className="space-y-6">
                {filterMode === 'all' && appUsage.length > 0 && (
                  <div className="h-64 w-full">
                    <ResponsiveContainer width="100%" height="100%">
                      <BarChart data={appUsage}>
                        <XAxis dataKey="appName" stroke="#64748b" fontSize={11} tickLine={false} />
                        <YAxis stroke="#64748b" fontSize={11} tickLine={false} />
                        <Tooltip
                          contentStyle={{
                            backgroundColor: '#ffffff',
                            borderColor: '#e2e8f0',
                            borderRadius: '12px',
                            color: '#0f172a',
                          }}
                        />
                        <Bar dataKey="durationMinutes" radius={[8, 8, 0, 0]}>
                          {appUsage.map((entry, index) => (
                            <Cell
                              key={`cell-${index}`}
                              fill={
                                entry.isBlocked || (entry.packageName && blockedSet.has(entry.packageName))
                                  ? '#e11d48'
                                  : chartColors[index % chartColors.length]
                              }
                            />
                          ))}
                        </Bar>
                      </BarChart>
                    </ResponsiveContainer>
                  </div>
                )}

                <div className="divide-y divide-slate-200">
                  {displayedApps.map((app, idx) => {
                    const isBlocked = Boolean(app.isBlocked);
                    const isBusy = Boolean(app.packageName && togglingPkg === app.packageName);
                    return (
                      <div
                        key={app.packageName || `${app.appName}-${idx}`}
                        className="py-3.5 flex items-center justify-between gap-4 text-xs"
                      >
                        <div className="min-w-0">
                          <div className="flex items-center gap-2">
                            <span
                              className={`font-bold truncate ${
                                isBlocked ? 'text-rose-700 line-through' : 'text-slate-900'
                              }`}
                            >
                              {app.appName}
                            </span>
                            {isBlocked && (
                              <Badge variant="danger" size="sm">
                                BLOCKED
                              </Badge>
                            )}
                          </div>
                          {app.packageName && (
                            <div className="font-mono text-[11px] text-slate-400 truncate mt-0.5">
                              {app.packageName}
                            </div>
                          )}
                        </div>

                        <div className="flex items-center gap-3 shrink-0">
                          <span className="font-mono text-teal-700 font-bold">
                            {app.durationMinutes} mins
                          </span>

                          {app.packageName && (
                            <Button
                              variant={isBlocked ? 'outline' : 'danger'}
                              size="sm"
                              isLoading={isBusy}
                              icon={
                                isBlocked ? (
                                  <LockOpen className="w-3.5 h-3.5 text-emerald-600" />
                                ) : (
                                  <Ban className="w-3.5 h-3.5" />
                                )
                              }
                              onClick={() => handleToggleBlock(app, !isBlocked)}
                            >
                              {isBlocked ? 'Unblock' : 'Block'}
                            </Button>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            )}
          </Card>
        </div>
      )}
    </div>
  );
};
