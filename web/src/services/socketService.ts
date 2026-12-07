import { io, Socket } from 'socket.io-client';

const getSocketBaseUrl = (): string => {
  const apiBase =
    import.meta.env.VITE_API_BASE_URL || 'https://guardianx-bd1f.onrender.com/api';
  if (apiBase.endsWith('/api/')) return apiBase.slice(0, -5);
  if (apiBase.endsWith('/api')) return apiBase.slice(0, -4);
  return apiBase;
};

class WebSocketService {
  private socket: Socket | null = null;

  connect(token: string): Socket | null {
    if (!token) return null;

    if (this.socket?.connected) {
      return this.socket;
    }

    if (this.socket) {
      this.socket.disconnect();
      this.socket = null;
    }

    this.socket = io(getSocketBaseUrl(), {
      transports: ['websocket', 'polling'],
      auth: { token },
      reconnection: true,
      reconnectionAttempts: 10,
      reconnectionDelay: 2000,
    });

    return this.socket;
  }

  disconnect(): void {
    if (this.socket) {
      this.socket.removeAllListeners();
      this.socket.disconnect();
      this.socket = null;
    }
  }

  get isConnected(): boolean {
    return Boolean(this.socket?.connected);
  }

  on(event: string, listener: (payload: any) => void): () => void {
    const token = localStorage.getItem('guardianx_access_token');
    if (!this.socket && token) {
      this.connect(token);
    }
    this.socket?.on(event, listener);
    return () => {
      this.socket?.off(event, listener);
    };
  }
}

export const socketService = new WebSocketService();
