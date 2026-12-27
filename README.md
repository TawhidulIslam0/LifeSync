# LifeSync — Flutter + Node.js + PostgreSQL

LifeSync is a personal everyday organizer: tasks, habits, expense tracking, and a shopping list in one mobile app. The Flutter client is written in Dart and the REST API is Node.js/Express with PostgreSQL persistence.

## Compatibility

- Flutter **3.38.1**
- Dart **3.10.0**
- Node.js **20+** (Node 22 recommended)
- PostgreSQL **16** (or Docker Desktop)

The Flutter app uses stable, null-safe packages and does not require Firebase, paid APIs, subscriptions, ads, or an AI key. A new account starts empty; no demo records are inserted.

## Project layout

```text
lifesync/
├── backend/
│   ├── src/
│   │   ├── middleware/auth.js
│   │   ├── routes/             # auth, tasks, habits, expenses, shopping
│   │   ├── db.js
│   │   └── server.js
│   ├── sql/schema.sql
│   ├── .env.example
│   └── package.json
├── flutter_app/
│   ├── lib/
│   │   ├── core/               # API environment config
│   │   ├── services/           # authenticated REST client
│   │   ├── screens/            # auth, dashboard, tasks, habits, money, shopping
│   │   ├── widgets/
│   │   └── main.dart
│   └── pubspec.yaml
└── docker-compose.yml
```

## 1. Start PostgreSQL

Install Docker Desktop and start its Linux engine, then from the project root:

```bash
docker compose up -d db
```

The first start creates the `lifesync` database and tables automatically. To inspect status:

```bash
docker compose ps
```

For an existing database, apply `backend/sql/migrations/001_notes.sql` once before using Notes.

## 2. Start the backend (Windows PowerShell or Git Bash)

```bash
cd backend
cp .env.example .env
```

Edit `.env` and replace `JWT_SECRET` with a long random secret (at least 32 characters). Keep the local database URL as-is when using the included Docker Compose service.

```bash
npm install
npm run dev
```

The API runs at `http://localhost:4000`. Verify it at `http://localhost:4000/health`; it should return `{"status":"ok","database":"connected"}`.

If you are using PowerShell and `cp` is unavailable, use `Copy-Item .env.example .env`.

## 3. Run Flutter

Open a second terminal:

```bash
cd flutter_app
flutter pub get
flutter run
```

For the Android emulator, the default API address is `http://10.0.2.2:4000/api`, which reaches the host PC. For a physical Android phone, edit `lib/core/config.dart` and replace `192.168.1.10` with your PC's LAN IPv4 address, then connect both devices to the same Wi-Fi. For web, the API address defaults to `http://localhost:4000/api`.

If you have not generated platform folders for this Flutter project yet, run `flutter create .` once from `flutter_app/` before `flutter run`. Keep the existing `lib/` and `pubspec.yaml` files.

For Android development over local HTTP, add `android:usesCleartextTraffic="true"` to the `<application>` element in `flutter_app/android/app/src/main/AndroidManifest.xml` and ensure the manifest includes `<uses-permission android:name="android.permission.INTERNET" />`. Use HTTPS for production deployments; do not ship cleartext traffic enabled.

## Features implemented

- Email/password registration and login; bcrypt password hashing and JWT sessions.
- User-owned records are isolated by authenticated user ID.
- Tasks: create, list, prioritize, set due dates, complete/reopen, delete.
- Habits: create weekly goals, daily check-ins, weekly progress, delete.
- Expenses: record categorized spending, view this-month and lifetime totals, delete.
- Shopping list: add item and optional quantity, check off, delete.
- Dashboard overview with pending tasks, habits, and monthly spending.
- Global search across tasks, habits, expenses, and notes.
- Personal notes with offline editing and account sync.
- Shareable JSON backup of cached LifeSync records and settings.
- Pull-to-refresh, empty states, form validation, and readable API error messages.
- Backend security basics: Helmet, rate limiting, request-size limit, input validation, parameterized SQL, password hashing.

## API routes

| Method | Route | Auth | Purpose |
|---|---|---:|---|
| GET | `/health` | No | API/database health |
| POST | `/api/auth/register` | No | Create account |
| POST | `/api/auth/login` | No | Sign in |
| GET | `/api/me` | Yes | Current user |
| GET/POST | `/api/tasks` | Yes | List/create tasks |
| PATCH/DELETE | `/api/tasks/:id` | Yes | Update/delete task |
| GET/POST | `/api/habits` | Yes | List/create habits |
| POST/DELETE | `/api/habits/:id/check-in` or `/api/habits/:id` | Yes | Check in/delete |
| GET | `/api/expenses` | Yes | List expenses |
| GET | `/api/expenses/summary` | Yes | Spending totals and categories |
| POST | `/api/expenses` | Yes | Add expense |
| DELETE | `/api/expenses/:id` | Yes | Delete expense |
| GET/POST | `/api/shopping` | Yes | List/add shopping items |
| PATCH/DELETE | `/api/shopping/:id` | Yes | Check off/delete item |
| GET/POST | `/api/notes` | Yes | List/create personal notes |
| PATCH/DELETE | `/api/notes/:id` | Yes | Update/delete a note |
