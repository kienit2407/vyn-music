import '../../../player/domain/entities/playback_state.dart';
import '../../domain/entities/home_feed.dart';
import '../../domain/repositories/home_repository.dart';

/// Authorized local/original studio fixture catalog for Phase 7 end-to-end flow.
///
/// Zero third-party copyrighted media or external network calls; every track uses
/// original Vyn acoustic metadata, calibrated artwork accent seeds, and original
/// Enhanced-LRC `<mm:ss.xx>` timed words for real Karaoke synchronization testing.
class AuthorizedLocalHomeRepository implements HomeFeedRepository {
  const AuthorizedLocalHomeRepository();

  static const List<HomeMoodChipEntity> defaultChips = [
    HomeMoodChipEntity(id: 'focus', label: 'Focus'),
    HomeMoodChipEntity(id: 'chill', label: 'Chill'),
    HomeMoodChipEntity(id: 'late-night', label: 'Late night'),
    HomeMoodChipEntity(id: 'acoustic', label: 'Acoustic'),
  ];

  static const List<HomeTrackItemEntity> catalogItems = [
    HomeTrackItemEntity(
      track: TrackEntity(
        id: 'vyn_local_01',
        title: 'Midnight Vinyl Study',
        artists: [ArtistLinkEntity(name: 'Vyn Studio Ensemble')],
        albumName: 'Obsidian Sessions',
        durationSeconds: 214,
      ),
      accentArgb: 0xFFFF3048,
      moodIds: ['focus', 'late-night'],
      subtitle: 'Local studio master',
      lrcLyrics: '''
[00:00.00]<00:00.00>Soft <00:00.80>needle <00:01.60>drops <00:02.40>across <00:03.20>the <00:03.80>warm <00:04.40>groove
[00:05.50]<00:05.50>Glass <00:06.20>light <00:06.90>drifts <00:07.80>through <00:08.50>quiet <00:09.20>streets
[00:11.00]<00:11.00>Every <00:11.80>chord <00:12.60>holds <00:13.40>steady <00:14.20>in <00:14.80>the <00:15.40>dark
[00:17.20]<00:17.20>Single <00:18.00>clock <00:18.80>keeps <00:19.60>time <00:20.40>with <00:21.00>the <00:21.60>room
[00:23.00]<00:23.00>Warm <00:23.80>lamps <00:24.60>glow <00:25.40>above <00:26.20>the <00:27.00>open <00:27.80>desk
[00:29.50]<00:29.50>Pages <00:30.30>turn <00:31.10>while <00:31.90>midnight <00:32.80>rain <00:33.60>settles <00:34.40>in
[00:36.00]<00:36.00>Bass <00:36.80>notes <00:37.60>breathe <00:38.50>beneath <00:39.40>the <00:40.10>window <00:40.90>pane
[00:42.50]<00:42.50>Quiet <00:43.30>focus <00:44.20>carries <00:45.00>through <00:45.80>the <00:46.50>night
[00:48.20]<00:48.20>Tape <00:49.00>loops <00:49.80>fade <00:50.60>into <00:51.40>amber <00:52.20>air
[00:54.00]<00:54.00>Still <00:54.80>the <00:55.50>vinyl <00:56.30>turns <00:57.10>without <00:58.00>a <00:58.60>rush
''',
    ),
    HomeTrackItemEntity(
      track: TrackEntity(
        id: 'vyn_local_02',
        title: 'Mưa Đêm Phố Cổ Hà Nội (Bản Thu Mộc Phòng Thu)',
        artists: [
          ArtistLinkEntity(name: 'Lan Anh Acoustic'),
          ArtistLinkEntity(name: 'Minh Khôi Quartet'),
        ],
        albumName: 'Phố Nhỏ Sau Cơn Mưa',
        durationSeconds: 248,
      ),
      accentArgb: 0xFF38BDF8,
      moodIds: ['chill', 'acoustic', 'late-night'],
      subtitle: 'Acoustic room session',
      lrcLyrics: '''
[00:00.00]<00:00.00>Mưa <00:00.90>rơi <00:01.70>nhẹ <00:02.50>trên <00:03.30>mái <00:04.10>ngói <00:04.90>xưa
[00:06.20]<00:06.20>Ánh <00:07.00>đèn <00:07.80>vàng <00:08.70>soi <00:09.50>bóng <00:10.30>hàng <00:11.10>cây
[00:12.80]<00:12.80>Tiếng <00:13.60>đàn <00:14.40>ngân <00:15.30>vang <00:16.20>giữa <00:17.00>đêm <00:17.90>dài
''',
    ),
    HomeTrackItemEntity(
      track: TrackEntity(
        id: 'vyn_local_03',
        title: 'Amber Tape Drift',
        artists: [ArtistLinkEntity(name: 'Kairo Modular')],
        albumName: 'Analog Horizon',
        durationSeconds: 196,
      ),
      accentArgb: 0xFFF59E0B,
      moodIds: ['focus', 'chill'],
      subtitle: 'Analog tape loop',
      lrcLyrics: '''
[00:00.00]Warm tape hiss before the downbeat
[00:04.50]Harmonics bloom in amber glass
[00:09.00]No rush, just resonant air
''',
    ),
    HomeTrackItemEntity(
      track: TrackEntity(
        id: 'vyn_local_04',
        title: 'Velvet Rain on Cedar',
        artists: [ArtistLinkEntity(name: 'Sora Strings')],
        albumName: 'Chamber Sketches',
        durationSeconds: 262,
      ),
      accentArgb: 0xFF34D399,
      moodIds: ['acoustic', 'focus'],
      subtitle: 'Chamber recording',
    ),
    HomeTrackItemEntity(
      track: TrackEntity(
        id: 'vyn_local_05',
        title: 'Neon Tram at 2AM',
        artists: [ArtistLinkEntity(name: 'Nocturne Pulse')],
        albumName: 'After Hours Transit',
        durationSeconds: 184,
      ),
      accentArgb: 0xFFA78BFA,
      moodIds: ['late-night', 'chill'],
      subtitle: 'Midnight synth sketch',
    ),
  ];

  /// Full chip-independent lookup table for authorized catalog metadata & LRC.
  static final Map<String, HomeTrackItemEntity> catalogById =
      Map<String, HomeTrackItemEntity>.unmodifiable({
        for (final item in catalogItems) item.track.id: item,
      });

  @override
  Future<HomeFeedEntity> fetchHome({
    String? moodChipId,
    bool forceRefresh = false,
  }) async {
    final filtered = moodChipId == null
        ? catalogItems
        : catalogItems
              .where((item) => item.moodIds.contains(moodChipId))
              .toList(growable: false);

    return HomeFeedEntity(
      chips: defaultChips,
      activeChipId: moodChipId,
      shelves: [
        HomeShelfEntity(
          id: 'listen-again',
          title: 'Listen again',
          layout: HomeShelfLayout.horizontalCovers,
          items: filtered,
        ),
        HomeShelfEntity(
          id: 'quick-picks',
          title: 'Quick picks',
          layout: HomeShelfLayout.verticalTrackList,
          items: filtered.reversed.toList(growable: false),
        ),
      ],
    );
  }
}
