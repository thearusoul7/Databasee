-- =====================================================================
-- Laboratory Work 10: SQL Transactions and Isolation Levels

-- =====================================================================
-- 3.1 Setup
-- =====================================================================
DROP TABLE IF EXISTS accounts, products, sells;

CREATE TABLE accounts (
    id      SERIAL PRIMARY KEY,
    name    VARCHAR(100) NOT NULL,
    balance DECIMAL(10, 2) DEFAULT 0.00
);

CREATE TABLE products (
    id      SERIAL PRIMARY KEY,
    shop    VARCHAR(100) NOT NULL,
    product VARCHAR(100) NOT NULL,
    price   DECIMAL(10, 2) NOT NULL
);

INSERT INTO accounts (name, balance) VALUES
    ('Alice', 1000.00),
    ('Bob',    500.00),
    ('Wally',  750.00);

INSERT INTO products (shop, product, price) VALUES
    ('Joe''s Shop', 'Coke',  2.50),
    ('Joe''s Shop', 'Pepsi', 3.00);


-- =====================================================================
-- 3.2 Task 1: Basic Transaction with COMMIT
-- =====================================================================
BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
COMMIT;

SELECT name, balance FROM accounts ORDER BY id;
-- Output:
--    name  | balance
--   -------+---------
--    Alice |  900.00
--    Bob   |  600.00
--    Wally |  750.00
--   (3 rows)

-- a) Alice 900.00, Bob 600.00.
-- b) It is one transfer: money must leave Alice AND arrive at Bob. In one
--    transaction both changes are saved together or not at all (atomicity).
-- c) Alice would lose 100 but Bob would not get it - 100 disappears and the
--    data becomes inconsistent. Inside a transaction the unfinished first
--    UPDATE is rolled back after the crash.


-- =====================================================================
-- 3.3 Task 2: Using ROLLBACK
-- =====================================================================
BEGIN;
UPDATE accounts SET balance = balance - 500.00 WHERE name = 'Alice';
SELECT * FROM accounts WHERE name = 'Alice';
-- Output:
--    id | name  | balance
--   ----+-------+---------
--     1 | Alice |  400.00
--   (1 row)
ROLLBACK;

SELECT * FROM accounts WHERE name = 'Alice';
-- Output:
--    id | name  | balance
--   ----+-------+---------
--     1 | Alice |  900.00
--   (1 row)

-- a) 400.00 (900 - 500), visible only inside this transaction.
-- b) 900.00 - ROLLBACK undid the UPDATE.
-- c) When an error happens in the middle of an operation (a check fails,
--    not enough money, an exception in the application), when the user
--    cancels, or when a wrong value was entered - so no half-done changes
--    are saved.


-- =====================================================================
-- 3.4 Task 3: Working with SAVEPOINTs
-- =====================================================================
BEGIN;
UPDATE accounts SET balance = balance - 100.00 WHERE name = 'Alice';
SAVEPOINT my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Bob';
-- Oops, should transfer to Wally instead
ROLLBACK TO my_savepoint;
UPDATE accounts SET balance = balance + 100.00 WHERE name = 'Wally';
COMMIT;

SELECT name, balance FROM accounts ORDER BY id;
-- Output:
--    name  | balance
--   -------+---------
--    Alice |  800.00
--    Bob   |  600.00
--    Wally |  850.00
--   (3 rows)

-- a) Alice 800.00, Bob 600.00, Wally 850.00.
-- b) Bob was credited for a moment inside the transaction, but
--    ROLLBACK TO my_savepoint undid it, so in the final state Bob is unchanged.
-- c) Only the part after the savepoint is undone; the work before it
--    (Alice's debit) is kept, and the transaction continues. A new
--    transaction would require undoing and repeating everything.


-- =====================================================================
-- 3.5 Task 4: Isolation Level Demonstration (two sessions)
-- =====================================================================
-- Scenario A: READ COMMITTED
-- Terminal 1: BEGIN TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- Terminal 1: SELECT * FROM products WHERE shop = 'Joe''s Shop';
--             -> Coke 2.50, Pepsi 3.00
-- Terminal 2: BEGIN;
-- Terminal 2: DELETE FROM products WHERE shop = 'Joe''s Shop';
-- Terminal 2: INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Fanta', 3.50);
-- Terminal 2: COMMIT;
-- Terminal 1: SELECT * FROM products WHERE shop = 'Joe''s Shop';
--             -> Fanta 3.50
-- Terminal 1: COMMIT;
--
-- Scenario B: SERIALIZABLE (data reset to Coke/Pepsi first)
-- Terminal 1: BEGIN TRANSACTION ISOLATION LEVEL SERIALIZABLE;
-- Terminal 1: SELECT ...  -> Coke 2.50, Pepsi 3.00
-- Terminal 2: same DELETE + INSERT + COMMIT
-- Terminal 1: SELECT ...  -> Coke 2.50, Pepsi 3.00   (still the old data)
-- Terminal 1: COMMIT;
-- Terminal 1: SELECT ...  -> Fanta 3.50               (new transaction)
--
-- a) Before: Coke and Pepsi. After Terminal 2 commits: only Fanta.
-- b) Coke and Pepsi both times - it does not see Terminal 2's changes until
--    it ends its own transaction.
-- c) READ COMMITTED takes a new snapshot for every statement, so each SELECT
--    sees all data committed before it started. SERIALIZABLE takes one
--    snapshot for the whole transaction, so the transaction behaves as if it
--    ran alone; conflicting writes would fail with a serialization error.


-- =====================================================================
-- 3.6 Task 5: Phantom Read Demonstration (two sessions)
-- =====================================================================
-- Terminal 1: BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- Terminal 1: SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
--             -> 3.00 | 2.50
-- Terminal 2: BEGIN;
-- Terminal 2: INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Sprite', 4.00);
-- Terminal 2: COMMIT;
-- Terminal 1: SELECT MAX(price), MIN(price) FROM products WHERE shop = 'Joe''s Shop';
--             -> 3.00 | 2.50   (Sprite is not visible)
-- Terminal 1: COMMIT;
-- After COMMIT the same query gives 4.00 | 2.50.
--
-- a) No. In PostgreSQL REPEATABLE READ works on one snapshot for the whole
--    transaction, so the new row is not visible (PostgreSQL prevents
--    phantoms even at this level, stricter than the SQL standard requires).
-- b) A phantom read: a transaction runs the same query twice and the second
--    time gets NEW rows (or loses rows) because another transaction inserted
--    or deleted rows that match the condition and committed.
-- c) By the SQL standard - SERIALIZABLE. In PostgreSQL also REPEATABLE READ.


-- =====================================================================
-- 3.7 Task 6: Dirty Read Demonstration (two sessions)
-- =====================================================================
-- (Fanta must exist - it was added in Task 4)
-- Terminal 1: BEGIN TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
-- Terminal 1: SELECT * FROM products WHERE shop = 'Joe''s Shop';   -> Fanta 3.50
-- Terminal 2: BEGIN;
-- Terminal 2: UPDATE products SET price = 99.99 WHERE product = 'Fanta';   (no commit)
-- Terminal 1: SELECT * FROM products WHERE shop = 'Joe''s Shop';   -> Fanta 3.50
-- Terminal 2: ROLLBACK;
-- Terminal 1: SELECT * FROM products WHERE shop = 'Joe''s Shop';   -> Fanta 3.50
-- Terminal 1: COMMIT;
--
-- a) No. PostgreSQL accepts READ UNCOMMITTED but treats it as READ COMMITTED,
--    so dirty reads never happen. In a DBMS that allows them, Terminal 1
--    would see 99.99 - a price that was rolled back and never really existed;
--    any decision or report based on it would be wrong.
-- b) A dirty read: reading data changed by another transaction that has
--    not been committed yet (and may still be rolled back).
-- c) The application may act on values that are later undone, which breaks
--    consistency; the small speed gain is not worth wrong results.


-- =====================================================================
-- 4. Independent Exercises
-- =====================================================================

-- Exercise 1: transfer $200 from Bob to Wally only if Bob has enough money
-- FOR UPDATE locks Bob's row, so no other transaction can change his
-- balance between the check and the update. RAISE EXCEPTION aborts the
-- block, and everything done in it is rolled back.
DO $$
DECLARE
    v_amount  NUMERIC := 200.00;
    v_balance NUMERIC;
BEGIN
    SELECT balance INTO v_balance
    FROM accounts
    WHERE name = 'Bob'
    FOR UPDATE;

    IF v_balance IS NULL THEN
        RAISE EXCEPTION 'Account Bob not found';
    ELSIF v_balance < v_amount THEN
        RAISE EXCEPTION 'Insufficient funds: Bob has %, needs %', v_balance, v_amount;
    END IF;

    UPDATE accounts SET balance = balance - v_amount WHERE name = 'Bob';
    UPDATE accounts SET balance = balance + v_amount WHERE name = 'Wally';

    RAISE NOTICE 'Transferred % from Bob to Wally', v_amount;
END $$;

SELECT name, balance FROM accounts ORDER BY id;
-- Output:
--   NOTICE:  Transferred 200.00 from Bob to Wally
--    name  | balance
--   -------+---------
--    Alice |  800.00
--    Bob   |  400.00
--    Wally | 1050.00
--   (3 rows)

-- Same transfer with too large an amount (5000) - fails, nothing changes:
-- DO $$ ... v_amount NUMERIC := 5000.00; ... $$;
-- ERROR:  Insufficient funds: Bob has 400.00, needs 5000.00

-- Exercise 2: multiple savepoints
BEGIN;
INSERT INTO products (shop, product, price) VALUES ('Joe''s Shop', 'Juice', 5.00);
SAVEPOINT sp_inserted;
UPDATE products SET price = 6.00 WHERE product = 'Juice';
SAVEPOINT sp_updated;
DELETE FROM products WHERE product = 'Juice';
ROLLBACK TO sp_inserted;
COMMIT;

SELECT product, price FROM products ORDER BY id;
-- Output:
--    product | price
--   ---------+-------
--    Coke    |  2.50
--    Pepsi   |  3.00
--    Juice   |  5.00
--   (3 rows)

-- Final state: Juice exists with price 5.00. ROLLBACK TO sp_inserted undid
-- both the UPDATE and the DELETE (everything after that savepoint);
-- the INSERT, made before it, was committed.

-- Exercise 3: two users withdraw from the same account at the same time
-- (two sessions; Bob starts with 500, each withdraws 300)
--
-- READ COMMITTED:
-- T1: BEGIN ISOLATION LEVEL READ COMMITTED;
-- T2: BEGIN ISOLATION LEVEL READ COMMITTED;
-- T1: SELECT balance FROM accounts WHERE name = 'Bob';   -> 500 (enough)
-- T2: SELECT balance FROM accounts WHERE name = 'Bob';   -> 500 (enough)
-- T1: UPDATE accounts SET balance = balance - 300 WHERE name = 'Bob';
-- T1: COMMIT;
-- T2: UPDATE accounts SET balance = balance - 300 WHERE name = 'Bob';
-- T2: COMMIT;                                            -> succeeds
-- Result: balance = -100. Both checked 500, both withdrew: the account is
-- overdrawn (lost-update / write-skew problem).
--
-- REPEATABLE READ (or SERIALIZABLE):
-- same steps, but T2's UPDATE fails:
-- ERROR:  could not serialize access due to concurrent update
-- T2: ROLLBACK;
-- Result: balance = 200. Only one withdrawal went through; T2 must retry,
-- and on retry it sees 200 and refuses.
--
-- Fix that works at any level: lock the row while checking
--   SELECT balance FROM accounts WHERE name = 'Bob' FOR UPDATE;
-- T2 then waits until T1 commits and reads 200, so its check fails.

-- Exercise 4: Sally sees MAX < MIN
CREATE TABLE sells (
    shop    VARCHAR(50),
    product VARCHAR(50),
    price   DECIMAL(10, 2)
);

INSERT INTO sells VALUES
    ('Joe''s Bar', 'Bud',  2.50),
    ('Joe''s Bar', 'Miller', 3.00);

-- Without transactions (each statement commits on its own), the order is:
-- Sally (max):
SELECT MAX(price) AS max_price FROM sells WHERE shop = 'Joe''s Bar';
-- Output:
--    max_price
--   -----------
--         3.00
--   (1 row)
-- Joe (del):
DELETE FROM sells WHERE shop = 'Joe''s Bar';
-- Joe (ins):
INSERT INTO sells VALUES ('Joe''s Bar', 'Heineken', 3.50);
-- Sally (min):
SELECT MIN(price) AS min_price FROM sells WHERE shop = 'Joe''s Bar';
-- Output:
--    min_price
--   -----------
--         3.50
--   (1 row)
-- Sally got MAX = 3.00 (old prices) and MIN = 3.50 (new price): MAX < MIN.

-- Fix, in two sessions:
-- Joe groups his changes into one transaction, so nobody sees the half-done state:
--   BEGIN; DELETE ...; INSERT ...; COMMIT;
-- Sally reads both values inside one transaction with one snapshot:
--   BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
--   SELECT MAX(price) FROM sells WHERE shop = 'Joe''s Bar';
--   SELECT MIN(price) FROM sells WHERE shop = 'Joe''s Bar';
--   COMMIT;
-- Now Sally sees either only the old prices (3.00 / 2.50) or only the new
-- one (3.50 / 3.50), never a mix, so MAX >= MIN always.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ;
SELECT MAX(price) AS max_price, MIN(price) AS min_price
FROM sells WHERE shop = 'Joe''s Bar';
-- Output:
--    max_price | min_price
--   -----------+-----------
--         3.50 |      3.50
--   (1 row)
COMMIT;


-- =====================================================================
-- 5. Questions for Self-Assessment
-- =====================================================================
-- 1. Atomicity: a transfer debits Alice and credits Bob - both or nothing.
--    Consistency: a CHECK (balance >= 0) is never broken after COMMIT.
--    Isolation: two cashiers working on one account do not see each other's
--    unfinished work.
--    Durability: after COMMIT the transfer survives a power failure.
-- 2. COMMIT saves all changes of the transaction permanently; ROLLBACK
--    undoes all of them.
-- 3. When only the last steps are wrong and the earlier work should be kept
--    (Task 3: undo the credit to Bob, keep Alice's debit).
-- 4. READ UNCOMMITTED: sees uncommitted data (dirty reads); in PostgreSQL
--    works like READ COMMITTED. READ COMMITTED: each statement sees only
--    committed data, re-reads may differ (non-repeatable reads, phantoms).
--    REPEATABLE READ: rows already read do not change; phantoms allowed by
--    the standard (not in PostgreSQL). SERIALIZABLE: as if transactions ran
--    one after another; no anomalies, but some transactions fail and must
--    be retried.
-- 5. Reading another transaction's uncommitted changes; allowed only by
--    READ UNCOMMITTED.
-- 6. The same row read twice in one transaction gives different values:
--    T1 reads Alice = 1000, T2 updates her to 900 and commits, T1 reads
--    again and gets 900. Possible at READ COMMITTED.
-- 7. A repeated query returns new or missing rows because another
--    transaction inserted/deleted matching rows. Prevented by SERIALIZABLE
--    (and by REPEATABLE READ in PostgreSQL).
-- 8. READ COMMITTED has less overhead and never fails transactions with
--    serialization errors, so it handles many concurrent users with fewer
--    retries; SERIALIZABLE gives stronger guarantees but more aborted
--    transactions under heavy load.
-- 9. Each transaction works on a consistent view of the data, its changes
--    are invisible to others until COMMIT, and conflicting changes are
--    blocked or rejected, so the database always moves from one valid state
--    to another.
-- 10. They are lost: after restart the database uses its write-ahead log to
--     keep only committed transactions; uncommitted changes are rolled back.


-- =====================================================================
-- Conclusion
-- =====================================================================
-- A transaction groups several statements into one unit: COMMIT saves all
-- of them, ROLLBACK undoes all of them, and SAVEPOINT allows undoing only
-- part. The isolation level decides what a transaction sees of other
-- concurrent transactions: READ COMMITTED sees every new commit,
-- REPEATABLE READ and SERIALIZABLE work on one snapshot. PostgreSQL never
-- allows dirty reads and also blocks phantoms at REPEATABLE READ. The
-- withdrawal and MAX < MIN examples show that without proper transactions
-- concurrent users can see or create inconsistent data.
