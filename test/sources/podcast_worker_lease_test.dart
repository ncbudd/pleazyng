import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/sources/podcast_work_lease.dart';
import 'package:plezy/sources/source_database.dart';
import 'package:plezy/sources/source_foreground_lease.dart';

class _ContendedRepository extends SourceRepository {
  _ContendedRepository(super.database, this.writer);

  final SourceDatabase writer;
  int attempts = 0;

  @override
  Future<void> savePreference(String profile, String key, Map<String, dynamic> value) async {
    attempts++;
    try {
      await super.savePreference(profile, key, value);
    } finally {
      if (attempts == 1) await writer.customStatement('ROLLBACK');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SourceDatabase database;
  late SourceRepository repository;
  setUp(() {
    database = SourceDatabase(NativeDatabase.memory());
    repository = SourceRepository(database);
  });
  tearDown(() => database.close());

  test('manual request survives a busy worker connection without repeating the download', () async {
    final dir = await Directory.systemTemp.createTemp('podcast-lock-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/shared.sqlite');
    final writer = SourceDatabase(NativeDatabase(file));
    addTearDown(writer.close);
    await writer.customSelect('SELECT 1').getSingle();
    final reader = SourceDatabase(NativeDatabase.createInBackground(file));
    addTearDown(reader.close);
    await reader.customStatement('PRAGMA busy_timeout=0');
    final foreground = _ContendedRepository(reader, writer);
    await writer.customStatement('BEGIN IMMEDIATE');
    var downloads = 0;
    await PodcastWorkLease.withForegroundPriority(foreground, 'p', () async {
      downloads++;
    });
    expect(foreground.attempts, 2);
    expect(downloads, 1);
    expect(await PodcastWorkLease.manualRequested(foreground, 'p'), isFalse);
  });

  test('foreground and headless engines cannot own one podcast journal together', () async {
    final first = await PodcastWorkLease.acquire(repository, 'p', heartbeat: false);
    expect(first, isNotNull);
    expect(await PodcastWorkLease.acquire(SourceRepository(database), 'p', heartbeat: false), isNull);
    final other = await PodcastWorkLease.acquire(repository, 'other', heartbeat: false);
    expect(other, isNotNull);
    await first!.release();
    final next = await PodcastWorkLease.acquire(repository, 'p', heartbeat: false);
    expect(next, isNotNull);
    await next!.release();
    await other!.release();
  });

  test('crashed worker expires; stale renewal and release cannot steal its successor', () async {
    var now = DateTime.utc(2026, 12, 10);
    final first = (await PodcastWorkLease.acquire(repository, 'p', now: () => now, heartbeat: false))!;
    now = now.add(const Duration(minutes: 3));
    expect(first.valid, isFalse);
    final next = (await PodcastWorkLease.acquire(repository, 'p', now: () => now, heartbeat: false))!;
    expect(await first.renew(), isFalse);
    await first.release();
    expect(await next.renew(), isTrue);
    expect(await PodcastWorkLease.acquire(repository, 'p', now: () => now, heartbeat: false), isNull);
    await next.release();
  });

  test('released worker cannot resurrect itself through a late renewal', () async {
    final lease = (await PodcastWorkLease.acquire(repository, 'p', heartbeat: false))!;
    final renewal = lease.renew();
    await lease.release();
    await renewal;
    expect(lease.valid, isFalse);
    final next = await PodcastWorkLease.acquire(repository, 'p', heartbeat: false);
    expect(next, isNotNull);
    await next!.release();
  });

  test('manual download intent blocks new automated work and expires after a crashed requester', () async {
    var now = DateTime.utc(2026, 12, 10);
    await repository.savePreference('p', PodcastWorkLease.manualRequestKey, {
      'owner': 'foreground',
      'until': now.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
    });
    expect(await PodcastWorkLease.acquire(repository, 'p', now: () => now, heartbeat: false), isNull);
    final manual = await PodcastWorkLease.acquire(repository, 'p', now: () => now, heartbeat: false, manual: true);
    expect(manual, isNotNull);
    await manual!.release();
    now = now.add(const Duration(minutes: 3));
    final automatic = await PodcastWorkLease.acquire(repository, 'p', now: () => now, heartbeat: false);
    expect(automatic, isNotNull);
    await automatic!.release();
  });

  test('deleted profile tombstones reject an old worker using another repository instance', () async {
    final stale = SourceRepository(database);
    await repository.forgetProfile('p');
    expect(await PodcastWorkLease.acquire(stale, 'p', heartbeat: false), isNull);
    expect(await PodcastWorkLease.acquire(stale, 'p', heartbeat: false, manual: true), isNull);
  });

  test('headless cleanup preserves a foreground owner until explicit retirement', () async {
    final owner = await SourceForegroundLease.acquire(repository, 'p');
    var deleted = false;
    Future<void> remove() async {
      deleted = true;
    }

    expect(await SourceForegroundLease.runWhenUnused(repository, 'p', remove), isFalse);
    expect(deleted, isFalse);
    expect(await SourceForegroundLease.runWhenUnused(repository, 'p', remove, allowedOwner: owner.owner), isTrue);
    deleted = false;
    final second = await SourceForegroundLease.acquire(repository, 'p');
    expect(await SourceForegroundLease.runWhenUnused(repository, 'p', remove, allowedOwner: owner.owner), isFalse);
    expect(deleted, isFalse);
    await owner.release();
    expect(await SourceForegroundLease.runWhenUnused(repository, 'p', remove), isFalse);
    await second.release();
    expect(await SourceForegroundLease.runWhenUnused(repository, 'p', remove), isTrue);
    expect(deleted, isTrue);
  });

  test('only confirmed dead processes are pruned, without a timer-based reader expiry', () async {
    await repository.savePreference('p', 'source-foreground-owners-v1', {
      'owners': {
        'suspended': {'pid': 101},
        'crashed': {'pid': 102},
      },
    });
    var deleted = false;
    expect(
      await SourceForegroundLease.runWhenUnused(repository, 'p', () async {
        deleted = true;
      }, processAlive: (process) => process == 101),
      isFalse,
    );
    expect(deleted, isFalse);
    expect(
      await SourceForegroundLease.runWhenUnused(repository, 'p', () async {
        deleted = true;
      }, processAlive: (_) => false),
      isTrue,
    );
    expect(deleted, isTrue);
  });

  test('process probe recognizes this process and treats invalid IDs conservatively', () {
    expect(sourceProcessMayBeAlive(pid), isTrue);
    expect(sourceProcessMayBeAlive(0), isTrue);
    expect(sourceProcessMayBeAlive(-1), isTrue);
    expect(sourceProcessMayBeAlive(0x100000000), isTrue);
  });
}
