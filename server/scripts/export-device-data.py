"""Export an already stopped/backed-up HarmonyOS app into a private migration file."""
import argparse
import json
import sqlite3
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path

TABLES = ['user', 'event', 'event_item', 'team', 'team_member', 'registration',
          'venue', 'event_time_slot', 'schedule', 'match_result',
          'event_announcement', 'operation_log']


def preferences(path):
    if not path.exists():
        return {}
    return {child.attrib.get('name', child.attrib.get('key')): child.text or ''
            for child in ET.parse(path).getroot() if child.tag == 'string'}


def export(source, destination):
    connection = sqlite3.connect(source / 'rdb' / 'CampusSports.db')
    connection.row_factory = sqlite3.Row
    tables = {table: [dict(row) for row in connection.execute(f'SELECT * FROM "{table}"')]
              for table in TABLES}
    # Native backup folds the WAL into a portable, consistent copy.
    backup = sqlite3.connect(source / 'CampusSports-before-online.sqlite')
    connection.backup(backup)
    backup.close()
    connection.close()
    account_safe = "~()*!.'-"
    users = {f"{row['id']}_{urllib.parse.quote(row['account'], safe=account_safe)}": row['id']
             for row in tables['user']}
    event_ids = {row['id'] for row in tables['event']}
    tables['follow_event'] = []
    for key, value in preferences(source / 'preferences' / 'campus_sports_followed_events').items():
        user_id = users.get(key.removeprefix('followed_events_'))
        if user_id:
            for event_id in dict.fromkeys(json.loads(value)):
                if event_id in event_ids:
                    tables['follow_event'].append({'user_id': user_id, 'event_id': event_id, 'created_at': 0})
    tables['event_view'] = []
    tables['event_demo_baseline'] = []
    engagement = preferences(source / 'preferences' / 'campus_sports_event_engagement')
    for key, value in engagement.items():
        if key.startswith('event_views_'):
            event_id = int(key.removeprefix('event_views_'))
            for viewer in json.loads(value):
                user_id = users.get(viewer['accountKey'])
                if user_id and event_id in event_ids:
                    tables['event_view'].append({'event_id': event_id, 'user_id': user_id,
                        'view_count': viewer['count'], 'last_viewed_at': viewer['lastViewedAt']})
    for row in json.loads(engagement.get('event_demo_baselines_v1', '[]')):
        if row['eventId'] in event_ids:
            tables['event_demo_baseline'].append({'event_id': row['eventId'], 'identity': row['identity'],
                'view_count': row['views'], 'follower_count': row['followers']})
    destination.write_text(json.dumps({'version': 1, 'tables': tables}, ensure_ascii=False), encoding='utf-8')
    print(json.dumps({table: len(rows) for table, rows in tables.items()}, ensure_ascii=False))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    parser.add_argument('destination', type=Path)
    arguments = parser.parse_args()
    export(arguments.source, arguments.destination)
