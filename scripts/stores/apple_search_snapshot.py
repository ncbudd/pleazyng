"""Sample public iOS software results. No credentials or store writes."""
import argparse
import csv
from datetime import datetime, timezone
import json
import sys
import time
from urllib.parse import urlencode
from urllib.request import urlopen

APP_ID = 6826955231
QUERIES = (
    'pleazyng', 'plex player', 'jellyfin player', 'emby player',
    'personal media player', 'audiobook player', 'comic reader', 'iptv player',
    'plex jellyfin emby', 'offline media player', 'opds reader', 'nas video player',
)


def sample(country, term):
    params = urlencode(dict(term=term, country=country, entity='software', limit=50))
    with urlopen('https://itunes.apple.com/search?' + params, timeout=20) as response:
        rows = json.load(response)['results']
    position = next((i for i, row in enumerate(rows, 1) if row['trackId'] == APP_ID), '')
    return len(rows), position, [row['trackName'] for row in rows[:3]]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('queries', nargs='*', default=QUERIES)
    args = parser.parse_args()
    writer = csv.writer(sys.stdout)
    writer.writerow(['utc', 'country', 'query', 'returned', 'position', 'first_three'])
    failed = False
    for country in ('us', 'ca'):
        for term in args.queries:
            try:
                count, position, leaders = sample(country, term)
                writer.writerow([datetime.now(timezone.utc).isoformat(), country, term,
                                 count, position, json.dumps(leaders, ensure_ascii=False)])
            except (OSError, ValueError, KeyError, TypeError) as error:
                print(country, term, error, file=sys.stderr)
                failed = True
            time.sleep(3.2)
    return int(failed)


if __name__ == '__main__':
    sys.exit(main())
