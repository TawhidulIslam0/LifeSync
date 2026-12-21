# LifeSync API

Node.js 20+ / Express 4 / PostgreSQL 16.

1. Copy `.env.example` to `.env` and set a unique `JWT_SECRET`.
2. Start PostgreSQL using `docker compose up -d db` from the repository root.
3. Run `npm install && npm run dev` in this directory.
4. Check `GET http://localhost:4000/health`.

The SQL schema is applied by Docker on the database's first initialization. For an existing database, apply `sql/schema.sql` with `psql`.
