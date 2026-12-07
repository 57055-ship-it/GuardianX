import { apiClient } from './client';
import { AppUsageItem, BlockedAppEntry } from '../types';

export const usageApi = {
  getScreenTime: async (childId: string): Promise<{ totalScreenTimeMinutes: number; date: string }> => {
    try {
      const res = await apiClient.get<any>(`/usage/screen-time/${childId}`);
      const duration = res.data?.totalScreenTimeMinutes ?? res.data?.totalDuration ?? 0;
      return {
        totalScreenTimeMinutes: Number(duration),
        date: res.data?.date || new Date().toISOString().split('T')[0],
      };
    } catch {
      return { totalScreenTimeMinutes: 0, date: new Date().toISOString().split('T')[0] };
    }
  },

  getAppUsage: async (childId: string): Promise<{ appUsage: AppUsageItem[]; isIOSUnavailable?: boolean }> => {
    try {
      const res = await apiClient.get<any>(`/usage/app-usage/${childId}`);
      const rawList: any[] = res.data?.appUsage || res.data?.usages || [];
      const appUsage: AppUsageItem[] = rawList.map((item) => ({
        appName: item.appName || item.packageName || 'Unknown App',
        packageName: item.packageName,
        durationMinutes: Number(item.durationMinutes ?? item.usageDuration ?? 0),
        sessionCount: item.sessionCount ?? 1,
        isBlocked: Boolean(item.isBlocked),
      }));
      return {
        appUsage,
        isIOSUnavailable: res.data?.isIOSUnavailable || false,
      };
    } catch {
      return { appUsage: [], isIOSUnavailable: true };
    }
  },

  getBlockedApps: async (childId: string): Promise<BlockedAppEntry[]> => {
    try {
      const res = await apiClient.get<any>(`/usage/blocked-apps/${childId}`);
      const rawList: any[] = res.data?.blockedApps || [];
      return rawList
        .filter((item) => item && item.packageName)
        .map((item) => ({
          packageName: String(item.packageName),
          appName: String(item.appName || item.packageName),
          blockedAt: item.blockedAt,
        }));
    } catch {
      return [];
    }
  },

  toggleBlockApp: async (payload: {
    childId: string;
    packageName: string;
    appName: string;
    isBlocked: boolean;
  }): Promise<{ success: boolean; isBlocked: boolean; blockedApps: BlockedAppEntry[] }> => {
    const res = await apiClient.post<any>('/usage/block-app', payload);
    return {
      success: Boolean(res.data?.success),
      isBlocked: Boolean(res.data?.isBlocked),
      blockedApps: Array.isArray(res.data?.blockedApps) ? res.data.blockedApps : [],
    };
  },
};
