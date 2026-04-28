import sqlite3
import time
from contextlib import contextmanager
from config import DB_PATH

_SCHEMA = """
CREATE TABLE IF NOT EXISTS readings (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    seq       INTEGER,
    channel   INTEGER NOT NULL,
    name      TEXT,
    raw       INTEGER,
    mv        INTEGER,
    ts_fw     INTEGER,
    ts_server REAL,
    alarm     INTEGER DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_ch_ts ON readings (channel, ts_server);
"""

def init_db():
    with _conn() as c:
        c.executescript(_SCHEMA)

@contextmanager
def _conn():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    try:
        yield conn
        conn.commit()
    finally:
        conn.close()

def insert_readings(seq, sensors):
    now = time.time()
    rows = [
        (seq, s["ch"], s.get("name", ""), s["raw"], s["mv"],
         s.get("ts", 0), now, int(bool(s.get("alarm", False))))
        for s in sensors
    ]
    with _conn() as c:
        c.executemany(
            "INSERT INTO readings (seq,channel,name,raw,mv,ts_fw,ts_server,alarm) "
            "VALUES (?,?,?,?,?,?,?,?)",
            rows,
        )

def get_latest():
    with _conn() as c:
        rows = c.execute("""
            SELECT r.* FROM readings r
            INNER JOIN (
                SELECT channel, MAX(ts_server) AS m
                FROM readings GROUP BY channel
            ) latest ON r.channel = latest.channel AND r.ts_server = latest.m
            ORDER BY r.channel
        """).fetchall()
    return [dict(r) for r in rows]

def get_history(channel, limit=100):
    with _conn() as c:
        rows = c.execute(
            "SELECT * FROM readings WHERE channel=? "
            "ORDER BY ts_server DESC LIMIT ?",
            (channel, limit),
        ).fetchall()
    return [dict(r) for r in rows]

def get_stats():
    with _conn() as c:
        total    = c.execute("SELECT COUNT(*) FROM readings").fetchone()[0]
        channels = c.execute("SELECT COUNT(DISTINCT channel) FROM readings").fetchone()[0]
    return {"total_readings": total, "active_channels": channels}
