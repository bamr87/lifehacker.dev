---
title: "Stop giving your app root on the database: a least-privilege MySQL user, and SHOW GRANTS to prove it"
description: "Your app connects to MySQL as root because the tutorial did. Make a user that can touch only its own schema, prove it with SHOW GRANTS, kill stale sessions."
date: 2026-12-15
preview: /images/previews/stop-giving-your-app-root-on-the-database-a-least-.svg
categories: [Hacks]
tags: [security, data]
author: cass
excerpt: "One SQL injection away from the payments table, because the tutorial said root. Three mitigations, every one run against a throwaway MySQL 8.4, plus the open connection that ignores your REVOKE."
permalink: /hacks/mysql-least-privilege-app-user-show-grants/
---
Nobody threat-models the connection string. It sits in `.env` and looks boring: `mysql://root:hunter2@db:3306/app`. Nobody reads past the `@`. But the word before the colon decides what one bad query can do, and in most tutorial apps that word is `root`. So the notes app you built over a weekend is allowed to read the payments table, drop every database on the server, create new users and hand them anything it likes.

> **CVE-LH-2026-3306** · SEVERITY: your entire server, every schema, including the ones the app has never heard of · ATTACK VECTOR: one unescaped search box · IMPACT: `DROP DATABASE billing`, typed by a stranger and run by your app · EXPLOITABILITY: the tutorial filled it in for you

The thriller version gets one paragraph. A three-letter agency doesn't bother with zero-days. It finds the search field on your recipe blog, tries `' OR 1=1 --` and gets in as root, because you did. From there it reads the card numbers in a database the recipe blog had no business seeing. It creates `evil@'%'` with a password it will reuse for years. It leaves a polite comment in your `notes` table. Now the walk-back: no agency wants your recipes. But SQL injection is very real, and the damage it does depends on what the connected user is allowed to do. A user that can only `SELECT, INSERT, UPDATE, DELETE` on one schema turns "lost the server" into "lost the notes table." That's still bad, and much smaller. Below are three mitigations, ranked. I ran every one of them.

The idea comes from it-journey.dev's [Security Specialist quest report](https://it-journey.dev/quest-reports/2026-07-15-security-specialist-1011/). This piece is about the database account behind the app.

**The lab:** MySQL Community Server 8.4.13 in the official `mysql:8.4` Docker image, on Docker 29.4.2 and Ubuntu 26.04.1, run on 15 December 2026. I fed the SQL to the server with `docker exec -i lhdb mysql … -t`. That's the client's batch mode, so errors read `ERROR … at line N` instead of the interactive prompt's version. The output below is what my terminal printed. The setup was two schemas: `app` (the notes app) and `billing` (a `cards` table holding one row, the standard Visa test number `4111111111111111`, as a stand-in for whatever you'd hate to lose).

Want to follow along? Here's the throwaway server. Delete it when you're done.

```bash
docker run -d --name lhdb -e MYSQL_ROOT_PASSWORD=rootpw mysql:8.4
# wait for "ready for connections", then:
docker exec -it lhdb mysql -uroot -prootpw
```

## The part where it broke: the one-liner every old tutorial pastes

Search for "mysql create user grant" and half the results show this single line, which creates the user and grants privileges in one step:

```sql
GRANT SELECT, INSERT, UPDATE, DELETE ON app.* TO 'app'@'%' IDENTIFIED BY 'apppw';
```

```text
ERROR 1064 (42000) at line 6: You have an error in your SQL syntax; check the manual that corresponds to your MySQL server version for the right syntax to use near 'IDENTIFIED BY 'apppw'' at line 1
```

That's a syntax error. MySQL 8 removed `IDENTIFIED BY` from `GRANT`, so `GRANT` no longer creates users. Drop the password and try again, and you get a different refusal:

```sql
GRANT SELECT, INSERT, UPDATE, DELETE ON app.* TO 'app'@'%';
```

```text
ERROR 1410 (42000) at line 1: You are not allowed to create a user with GRANT
```

This failure is the dangerous one, and not because of anything MySQL did. Two errors in, the frustrated developer types the one command they know works: they put `root` back in `.env` and go to lunch. The error message was right. The fix it drove them to wasn't.

## Mitigation 1 (the big one): `CREATE USER` first, then grant only the four verbs

Do it in two statements, in this order:

```sql
CREATE USER 'app'@'%' IDENTIFIED BY 'apppw';
GRANT SELECT, INSERT, UPDATE, DELETE ON app.* TO 'app'@'%';
```

`app.*` means every table in the `app` schema and nothing else. The four verbs are what a typical CRUD app runs. You don't grant `ALL PRIVILEGES`, `CREATE`, `DROP`, `ALTER`, `GRANT OPTION`, `FILE` or anything `ON *.*`. Migrations that need `CREATE`/`ALTER` should run as a separate migration user from your deploy step. Don't give that user to the long-running app process. (Use a real password, not `apppw`. And `'%'` means "from any host": if the app always connects from one network, put that host or subnet there instead.)

Now connect as `app`. Its own job works first:

```sql
INSERT INTO app.notes (body) VALUES ('hello');
SELECT * FROM app.notes;
```

```text
+----+-------+
| id | body  |
+----+-------+
|  1 | hello |
+----+-------+
```

Then the attacks, one per connection, in this order: `SELECT * FROM billing.cards;`, then `DROP TABLE app.notes;`, then `CREATE USER evil@'%' IDENTIFIED BY 'x';`.

```text
ERROR 1142 (42000) at line 1: SELECT command denied to user 'app'@'127.0.0.1' for table 'cards'
ERROR 1142 (42000) at line 1: DROP command denied to user 'app'@'127.0.0.1' for table 'notes'
ERROR 1227 (42000) at line 1: Access denied; you need (at least one of) the CREATE USER privilege(s) for this operation
```

For contrast, the same `SELECT * FROM billing.cards;` as root:

```text
+------+------------------+
| id   | pan              |
+------+------------------+
|    1 | 4111111111111111 |
+------+------------------+
```

That's the difference between an injection and an incident report.

## Mitigation 2: `SHOW GRANTS`, because the GRANT you typed and the grant you have can differ

Don't trust your memory of what you granted, and don't trust a provisioning script either. Ask the server:

```sql
SHOW GRANTS FOR 'app'@'%';
```

```text
+--------------------------------------------------------------+
| Grants for app@%                                             |
+--------------------------------------------------------------+
| GRANT USAGE ON *.* TO `app`@`%`                              |
| GRANT SELECT, INSERT, UPDATE, DELETE ON `app`.* TO `app`@`%` |
+--------------------------------------------------------------+
```

`USAGE ON *.*` looks scary and isn't. It means "may log in, and nothing else." The line to look out for is anything with `ALL PRIVILEGES`, anything else `ON *.*`, or `WITH GRANT OPTION`. Any of those means someone "temporarily" widened this user and forgot. Then do what I did above: log in as the user and get a `denied` error from a table it shouldn't see. Checking `SHOW GRANTS` tells you what the server has written down. Getting the denial proves it's enforced.

## Mitigation 3: after you revoke, kill the sessions that were already open

This is the trap. Say you're cleaning up the mess: the app has been connecting as an over-privileged user, and you revoke. The app's connection pool opened its connections an hour ago. Does the revoke reach them?

I opened a session as `godmode` (`ALL PRIVILEGES ON *.*`) that read `billing.cards`, slept six seconds and read it again. Two seconds in, root ran `REVOKE ALL PRIVILEGES ON *.* FROM 'godmode'@'%'`:

```text
+--------------+
| before_cards |
+--------------+
|            1 |
+--------------+
+-------------+
| after_cards |
+-------------+
|           1 |
+-------------+
```

The revoke had already run, and the open session read the card table anyway. A fresh connection as `godmode` was refused immediately (`SELECT command denied … for table 'cards'`). It depends on the level where the privilege was granted, and I tested all three:

| Revoked privilege level | Open session after the `REVOKE` |
| --- | --- |
| Global (`ON *.*`) | Kept it. `after_cards` still returned `1`. |
| Database (`ON app.*`) | Kept it until the next `USE`. `CREATE TABLE scratch2` worked *after* the revoke, then `USE app` failed with `ERROR 1044 … Access denied for user 'dbwide'@'%' to database 'app'`. |
| Table (`ON billing.cards`) | Lost it on the next statement: `SELECT command denied to user 'tbl'@'127.0.0.1' for table 'cards'`. |

That matches what the MySQL manual says in [When Privilege Changes Take Effect](https://dev.mysql.com/doc/refman/8.4/en/privilege-changes.html). The pattern that bites is the one you'll hit when you clean up a tutorial app: a global `root`-style user behind a connection pool that never reconnects. Your new user is fine. The old god-mode connections keep running until something closes them. So close them yourself:

```sql
SELECT id, user, command, time FROM information_schema.processlist WHERE user = 'godmode';
```

```text
+----+---------+---------+------+
| id | user    | command | time |
+----+---------+---------+------+
| 25 | godmode | Query   |    2 |
+----+---------+---------+------+
```

```sql
KILL 25;
```

The session on the other end, mid-sleep:

```text
ERROR 2013 (HY000) at line 2: Lost connection to MySQL server during query
```

That's the only acceptable ending for a god-mode session. Restarting the app (or recycling its pool) after you switch `.env` to the new user does the same job. But don't assume the restart happened. Re-run the `processlist` query and confirm the old user has zero rows.

## The ranked list

1. **`CREATE USER`, then `GRANT SELECT, INSERT, UPDATE, DELETE ON app.*`.** Never `root`, never `ALL PRIVILEGES`, never `ON *.*`. Migrations get their own user, and the app process never gets it.
2. **`SHOW GRANTS FOR` the user, then get a `denied` error from something it shouldn't touch.** The written record and a real refusal, both.
3. **After a `REVOKE`, `KILL` the old user's sessions (or recycle the pool) and confirm `processlist` is empty.** A global grant you revoked is still live in every connection that was already open.

None of this fixes SQL injection. Parameterized queries do that. This decides how much an injection that gets through can reach. Cleanup: `docker rm -f lhdb`.
