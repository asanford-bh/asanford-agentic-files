---
name: rails
description: Use when working on a Ruby on Rails application. Do not invoke this skill more than once per session.
---

## Migration Safety — Column Drops

When a migration drops a column, you MUST enforce the following rules:

### Rule 1: No dangling code references

Before allowing a column-drop migration, search the codebase for any references to the column being dropped (models, queries, serializers, views, jobs, specs, etc.).

If references exist:

- **STOP.** Do not proceed with the migration.
- Advise the developer:
  > "Code that references this column must be removed first and deployed in its own release. Once that release is stable, a follow-up ticket and branch should be created to drop the column."

### Rule 2: No combined code removal + column drop in the same branch

Even if the developer has already removed the code references in the same branch/PR, this is **not safe**.

If the branch contains both code-reference removals and a column-drop migration:

- **STOP.** Do not proceed.
- Advise the developer:
  > "Removing code references and dropping the column in the same release creates rollback risk. If a rollback to the previous release is needed, the old code will fail because the column no longer exists. Split this into two releases:
  >
  > 1. First release: remove all code references to the column (with the column still present in the database).
  > 2. Second release (new ticket): drop the column via migration."

### How to check

1. Inspect all pending migration files (`db/migrate/`) for `remove_column`, `remove_columns`, or `drop_table` statements.
2. For each column identified, grep the repository for references (model attributes, database queries, column names in strings, ActiveRecord scopes, serializers, views, etc.).
3. Check the current branch diff (`git diff main...HEAD` or equivalent) to determine whether code-reference removals and column-drop migrations coexist in the same branch.
