---
name: sql-change
description: Make safe SQL Server changes — queries, stored procedures, schema migrations and data fixes. Use when writing or reviewing T-SQL, EF Core migrations or Dapper queries.
---

# SQL change

## Queries from C#

- Always parameterised: EF Core LINQ, Dapper parameters or `SqlParameter`. Never build SQL with
  `+`, `$"..."` or `string.Format`.
- List columns explicitly; never `SELECT *`.
- Read-only EF queries use `AsNoTracking()`; avoid N+1 with `Include` or a `Select` projection.
- Use `Microsoft.Data.SqlClient` (the old `System.Data.SqlClient` is banned).

## T-SQL style

- Keywords UPPERCASE, PascalCase identifiers, explicit `AS` aliases.
- Procedures start with `SET NOCOUNT ON; SET XACT_ABORT ON;` and wrap multi-statement writes in a transaction.
- Scripts are re-runnable: `CREATE OR ALTER`, `IF NOT EXISTS`.
- Set-based logic; no cursors; no functions on columns in `WHERE` (it defeats indexes).
- Avoid `NOLOCK`. Every `UPDATE`/`DELETE` has a `WHERE`.

## Schema changes

1. One migration per logical change, named for what it does.
2. New required columns: `NOT NULL` with a default, so existing rows stay valid.
3. Index new foreign keys and columns used in `WHERE`/`JOIN`.
4. Destructive changes (drop/rename) go in two releases: stop using it, then remove it.
5. Document how to apply the migration (see the update-docs skill).
