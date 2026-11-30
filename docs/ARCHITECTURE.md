# GuardianX System Architecture

```
                      GuardianX Mobile App (Flutter)
                                    |
                             Authentication
                                    |
                           Check Authenticated Role
                             /             \
                            /               \
                      PARENT                 CHILD
                         |                     |
                   ParentShell            ChildShell
                         \                 /
                          \               /
                REST API (HTTP) + Socket.IO (WebSocket)
                                  |
                      Node.js / Express + Socket.IO
                                  |
                   +------------------------------+
                   |  Middleware Stack:           |
                   |  - Authentication (JWT)      |
                   |  - Role Authorization (RBAC) |
                   |  - Tenant Isolation Check    |
                   |  - Entitlement Checker       |
                   |  - Socket.IO Room Isolation  |
                   +------------------------------+
                                  |
                           MongoDB / Mongoose
```

## Data Flow Layering
1. **Flutter Mobile**:
   - `UI Widgets`: Material 3 components consuming state from Providers.
   - `Providers`: State management handling business logic, REST sync & Socket.IO real-time listeners (`LocationProvider`, `SOSProvider`, `AlertProvider`, `GeofenceProvider`, `UsageProvider`, `ChildProvider`).
   - `Repositories`: Abstracting API calls.
   - `ApiClient`: Low-level HTTP client handling JWT tokens and standard error parsing.
   - `SocketService`: Singleton WebSocket client (`socket_io_client`) authenticated via JWT for real-time events (`location:updated`, `sos:received`, `alert:new`, `device:status`, `usage:blocked-apps-updated`).

2. **Node.js Express + Socket.IO Backend**:
   - `Routes`: Modular endpoint definitions `/api/auth`, `/api/children`, `/api/location`, `/api/sos`, `/api/usage`, `/api/routines`, etc.
   - `Middleware`: Enforces JWT verification, role access (`parent`/`child`), `tenantId` match, and SaaS entitlement checks.
   - `SocketService` (`src/services/socketService.js`): JWT socket auth, strict tenant room isolation (`family:<tenantId>`, `family:<tenantId>:parents`, `child:<childId>`), real-time GPS/SOS/alert/device/app-blocker broadcasting, and FCM fallback when parents are offline.
   - `Controllers`: Business logic and database query execution.
   - `Models`: Mongoose schemas with indexed `tenantId` fields.
