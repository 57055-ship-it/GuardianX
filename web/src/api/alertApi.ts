import { apiClient } from './client';
import { Alert } from '../types';

export const normalizeAlert = (raw: any): Alert => ({
  id: raw.id || raw._id || '',
  _id: raw._id || raw.id || '',
  tenantId: raw.tenantId || '',
  childId: typeof raw.childId === 'object' ? raw.childId?._id || raw.childId?.id : raw.childId,
  type: raw.type || 'info',
  severity: raw.severity || 'info',
  title: raw.title || 'Safety Notification',
  message: raw.message || '',
  isRead: Boolean(raw.isRead),
  timestamp: raw.timestamp || raw.createdAt || new Date().toISOString(),
  createdAt: raw.createdAt,
  childName: raw.childName || (typeof raw.childId === 'object' ? raw.childId?.name : undefined),
});

export const alertApi = {
  getAlerts: async (): Promise<Alert[]> => {
    try {
      const res = await apiClient.get<{ success: boolean; alerts: any[] }>('/alerts');
      return (res.data.alerts || []).map(normalizeAlert);
    } catch {
      return [];
    }
  },

  markAsRead: async (alertId: string): Promise<void> => {
    await apiClient.put(`/alerts/${alertId}/read`);
  },
};
