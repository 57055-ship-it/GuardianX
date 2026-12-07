# GuardianX - Implemented Features Specification

## 1. Authentication & Multi-Tenancy
- **Role-Based Authentication**: Supports `parent`, `child`, and `admin` roles with JWT access/refresh tokens and optional biometric login.
- **Tenant Isolation**: Every family is an independent SaaS tenant (`tenantId`). Multi-tenant data segregation is enforced at the backend service, Socket.IO room, and database layers.
- **Single Flutter App Architecture**: ONE mobile codebase (`com.mirza.guardianx`) serving custom role-tailored shells (`ParentShell` vs `ChildShell`), alongside dedicated React/TypeScript Parent Web (`web/`) and Super Admin (`admin/`) portals.

## 2. Secure Device Pairing & Live Telemetry
- **Temporary Pairing Codes**: Parent generates a 6-character single-use pairing code with a 15-minute expiration time.
- **Child Linking**: Child enters the pairing code on their device. The backend validates expiration, tenant ownership, and links the child's device ID.
- **Real-Time Telemetry**: Live battery percentage, charging state, online/offline presence, and last-seen updates streamed over Socket.IO and REST heartbeats.

## 3. Child Management & Device Monitoring
- **Child Profiles**: Parent can create, view, update, and remove child profiles within their subscription tier limit.
- **Device Status**: Real-time tracking of paired devices, platform metadata, and live connectivity state.

## 4. Physical Safety, Real-Time Location & Safe Zone Geofencing
- **Live GPS Tracking**: Transparent GPS location reporting complying with official Android/iOS permissions, streamed in real time via Socket.IO.
- **Safe Zone Geofencing**: Configurable circular boundaries (Home, School, Tuition) using Haversine distance calculations with automatic enter/exit alerts.
- **Parent Map View**: Interactive map, address brief, location history timeline, and Google Maps handoff.

## 5. Emergency SOS & Real-Time Alert Engine
- **One-Tap SOS Distress**: Prominent child SOS button with confirmation dialog capturing live GPS coordinates.
- **Instant Alert Dispatch**: Real-time Socket.IO broadcasts to parent devices with Firebase Cloud Messaging (FCM) push notification fallback when offline.

## 6. Digital Wellbeing, Native App Blocking & Screen Time
- **UsageStats & Authentic App Metadata**: Privacy-preserving app usage collection with native Android app icon extraction and exact package-to-app-name resolution.
- **100% Non-Spyware**: Zero keylogging, zero password capture, zero private message reading, zero covert mic/camera recordings.
- **Native Android App Blocking**: Parents can remotely block/unblock apps from the Screen Time screen; changes sync immediately over Socket.IO to the child device's native `AppBlockerService`, `BlockerManager`, fullscreen `BlockedAppActivity` overlay, and `BootReceiver`.
- **Dedicated Blocked Apps Tab**: Both Parent Screen Time and Child Activity screens feature dedicated All vs. Blocked filters and restriction banners.

## 7. Family Routines, Hadith Sessions & Salah Focus
- **Prayer Reminders**: Configurable schedules for Fajr, Dhuhr, Asr, Maghrib, and Isha.
- **Interactive Hadith Sessions**: Arabic text, English translation, Urdu translation (`اردو ترجمہ`), authenticity grade, and completion check-ins.
- **Salah Focus & Mindful Pauses**: Prayer-window focus configuration with interactive Dhikr counter and Quran Ayah reflection pause modals.

## 8. Reports & Explainable Safety Insights
- **Daily & Weekly Reports**: Screen time totals, top used apps, safe zone events, SOS frequency, and completed routines.
- **Explainable Safety Insights**: Rule-based safety score (0–100) with clear rationale for screen-time anomalies, device inactivity, and safe-zone events.

## 9. Subscription-Ready SaaS Entitlements & Super Admin Plane
- **SaaS Tiers**:
  - `FREE`: Up to 1 child.
  - `FAMILY`: Up to 3 children + location history + advanced reports.
  - `PREMIUM`: Up to 5 children + safety insights + advanced analytics.
- **Backend Enforcement**: Server middleware validates entitlements before returning restricted data, and parents can manage their active tier directly in Parent Settings.
- **Super Admin Portal (`admin/`)**: Platform telemetry, tenant management, subscription plans, and immutable audit logs.
