import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Adds the native mpv/FFmpeg licenses to the in-app license browser.
void registerVolumeBalanceLicenses() {
  LicenseRegistry.addLicense(() async* {
    const entries = <String, List<String>>{
      'mpv / libmpv': [
        'mpv-Copyright.txt',
        'mpv-LICENSE.GPL.txt',
        'mpv-LICENSE.LGPL.txt',
      ],
      'FFmpeg libavfilter (dynaudnorm)': [
        'FFmpeg-LICENSE.md',
        'FFmpeg-COPYING.LGPLv2.1.txt',
        'FFmpeg-COPYING.LGPLv3.txt',
        'FFmpeg-COPYING.GPLv2.txt',
        'FFmpeg-COPYING.GPLv3.txt',
      ],
      'mpv / FFmpeg native build notices': ['NOTICE.md'],
    };
    for (final entry in entries.entries) {
      final text = StringBuffer();
      for (final file in entry.value) {
        text.writeln(
          await rootBundle.loadString('licenses/mpv-ffmpeg/$file'),
        );
      }
      yield LicenseEntryWithLineBreaks([entry.key], text.toString());
    }
  });
}
