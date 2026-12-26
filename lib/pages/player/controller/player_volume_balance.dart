import 'dart:ffi';
import 'dart:io';

/// Audio-chain configuration for the player's optional volume balance feature.
///
/// The normalizer is a quick-acting, whole-track leveler: 100 ms frames with a
/// seven-frame (about 0.7 seconds) smoothing window, 0.89 peak ceiling, at most
/// 5x (about +14 dB) gain, and 0.18 target RMS. It lowers loud passages and
/// lifts quiet passages, so pumping or louder background noise is possible.
/// It is not dialogue isolation. The chain retains the existing `scaletempo2`
/// pitch/tempo handling after normalization.
abstract final class PlayerVolumeBalance {
  /// The audio filter chain used by the player when volume balance is off.
  static const String defaultAudioFilter = 'scaletempo2=max-speed=8';

  /// FFmpeg's real-time dynamic loudness normalizer.
  static const String normalizer = 'dynaudnorm=f=100:g=7:p=0.89:m=5:r=0.18';

  /// The complete chain when volume balance is on.
  ///
  /// Normalize the original-speed audio first, then preserve pitch while
  /// media-kit applies its playback-rate scaling.
  static const String balancedAudioFilter =
      'lavfi=[$normalizer],$defaultAudioFilter';

  /// The packaged libmpv binaries with `dynaudnorm` are released for these
  /// targets. Other builds keep using the unmodified upstream library.
  static bool supportsTarget({
    required bool isWindows,
    required bool isAndroid,
    required Abi abi,
  }) {
    return (isWindows && abi == Abi.windowsX64) ||
        (isAndroid && abi == Abi.androidArm64);
  }

  static final bool isSupported = supportsTarget(
    isWindows: Platform.isWindows,
    isAndroid: Platform.isAndroid,
    abi: Abi.current(),
  );

  static String audioFilter({required bool enabled}) =>
      enabled ? balancedAudioFilter : defaultAudioFilter;

  /// Whether the current low-latency audio choice permits volume balance.
  ///
  /// Android's OpenSL ES output path conflicts with the lavfi audio chain.
  static bool allowsVolumeBalance({
    required bool isAndroid,
    required bool lowLatencyAudioEnabled,
  }) => !isAndroid || !lowLatencyAudioEnabled;

  /// Whether the current volume-balance choice permits low-latency audio.
  static bool allowsLowLatencyAudio({
    required bool isAndroid,
    required bool volumeBalanceEnabled,
  }) => !isAndroid || !volumeBalanceEnabled;

  /// Resolves volume balance for a new player, with low-latency audio winning
  /// if older preferences enabled both mutually exclusive options.
  static bool resolveVolumeBalance({
    required bool requested,
    required bool isAndroid,
    required bool lowLatencyAudioEnabled,
  }) =>
      requested &&
      allowsVolumeBalance(
        isAndroid: isAndroid,
        lowLatencyAudioEnabled: lowLatencyAudioEnabled,
      );
}
