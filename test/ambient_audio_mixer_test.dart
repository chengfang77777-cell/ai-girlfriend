import 'package:ai_girlfriend/data/ambient_audio_mixer.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeTrackPlayer implements AmbientTrackPlayer {
  String? lastAsset;
  double? volume;
  bool playing = false;
  bool disposed = false;
  int playCalls = 0;
  int stopCalls = 0;

  @override
  Future<void> playLoopAsset(String assetPath, double volume) async {
    playCalls++;
    lastAsset = assetPath;
    this.volume = volume;
    playing = true;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    playing = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
  }
}

void main() {
  test('plays looping real MP3 assets independently and scales by master volume',
      () async {
    final players = <String, FakeTrackPlayer>{};
    final mixer = AmbientAudioMixer(
      playerFactory: (id) => players[id] = FakeTrackPlayer(),
    );

    await mixer.setTrack('rain', true, 0.8);
    expect(players['rain']!.playing, isTrue);
    expect(players['rain']!.lastAsset, 'web/audio/rain.mp3');
    expect(players['rain']!.volume, closeTo(0.8 * 0.75, 1e-6));

    // Toggle another track concurrently
    await mixer.setTrack('ocean', true, 0.5);
    expect(players['ocean']!.playing, isTrue);
    expect(players['ocean']!.lastAsset, 'web/audio/ocean.mp3');

    await mixer.setMasterVolume(0.4);
    expect(players['rain']!.volume, closeTo(0.8 * 0.4, 1e-6));
    expect(players['ocean']!.volume, closeTo(0.5 * 0.4, 1e-6));

    await mixer.setTrack('rain', false, 0.8);
    expect(players['rain']!.playing, isFalse);
    expect(players['ocean']!.playing, isTrue);

    await mixer.dispose();
    expect(players['rain']!.disposed, isTrue);
    expect(players['ocean']!.disposed, isTrue);
  });

  test('sleep timer fades out over last 60s and stops all tracks with callback',
      () async {
    final players = <String, FakeTrackPlayer>{};
    var stoppedCallbackCount = 0;
    final mixer = AmbientAudioMixer(
      playerFactory: (id) => players[id] = FakeTrackPlayer(),
      onStoppedByTimer: () => stoppedCallbackCount++,
    );
    addTearDown(mixer.dispose);

    await mixer.setTrack('fireplace', true, 1.0);
    await mixer.setMasterVolume(1.0);
    await mixer.setTimerMinutes(2);

    // First 60s stay at full volume
    for (var i = 0; i < 60; i++) {
      await mixer.tickTimer();
    }
    expect(mixer.timerRemainingSec, 60);
    expect(mixer.fadeFactor, 1.0);
    expect(players['fireplace']!.volume, closeTo(1.0, 1e-6));

    // 30s into fade window -> 0.5 volume
    for (var i = 0; i < 30; i++) {
      await mixer.tickTimer();
    }
    expect(mixer.timerRemainingSec, 30);
    expect(mixer.fadeFactor, closeTo(0.5, 1e-6));
    expect(players['fireplace']!.volume, closeTo(0.5, 1e-6));

    // Finish remaining 30s -> stops all and triggers UI sync callback
    for (var i = 0; i < 30; i++) {
      await mixer.tickTimer();
    }
    expect(mixer.timerRemainingSec, 0);
    expect(players['fireplace']!.playing, isFalse);
    expect(stoppedCallbackCount, 1);
  });
}
