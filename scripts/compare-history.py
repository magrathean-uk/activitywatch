#!/usr/bin/env python3
"""Check that every event of an old ActivityWatch database exists in a new one.

Usage: compare-history.py <peewee-sqlite.v2.db> <sqlite.db>

Compares start, duration and data of each event, bucket by bucket. Events that
exist only in the new database are reported but are no error, because the new server
keeps recording. It may also have extended the last event of a bucket, so an
event with the same start and data and a longer duration counts as present.
The exit status is 1 when anything old is missing.
"""
import collections
import datetime
import json
import sqlite3
import sys

EPOCH = datetime.datetime(1970, 1, 1, tzinfo=datetime.timezone.utc)
MICROSECOND = datetime.timedelta(microseconds=1)


def connect(path):
    return sqlite3.connect(f"file:{path}?mode=ro", uri=True)


def canonical(text):
    return json.dumps(json.loads(text), sort_keys=True, ensure_ascii=False)


def old_events(db, key):
    rows = db.execute("select timestamp, duration, datastr from eventmodel where bucket_id=?", (key,))
    for timestamp, duration, data in rows:
        start = (datetime.datetime.fromisoformat(timestamp) - EPOCH) // MICROSECOND
        yield start, round(float(duration) * 1000), canonical(data)


def new_events(db, key):
    rows = db.execute("select starttime, endtime, data from events where bucketrow=?", (key,))
    for start, end, data in rows:
        yield start // 1000, round((end - start) / 1e6), canonical(data)


def main():
    old, new = connect(sys.argv[1]), connect(sys.argv[2])
    new_buckets = dict(new.execute("select name, id from buckets"))
    lost = total = 0
    for key, name in old.execute("select key, id from bucketmodel order by key").fetchall():
        if name not in new_buckets:
            print(f"MISSING BUCKET {name}")
            lost += 1
            continue
        before = collections.Counter(old_events(old, key))
        after = collections.Counter(new_events(new, new_buckets[name]))
        missing, extra = before - after, after - before
        longest = {(start, data): duration for start, duration, data in sorted(extra)}
        extended = [e for e in missing if longest.get((e[0], e[2]), 0) > e[1]]
        for event in extended:
            del missing[event]
        total += before.total()
        lost += missing.total()
        print(f"{name}: {before.total()} old, {missing.total()} missing, {len(extended)} extended, {extra.total()} only in new")
        for event in list(missing)[:3]:
            print("   missing:", event[0], event[1], event[2][:60])
    print(f"{total} old events, {lost} missing")
    return 1 if lost else 0


sys.exit(main())
