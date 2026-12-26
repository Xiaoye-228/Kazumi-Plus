# mpv / libmpv and FFmpeg notices

Kazumi Plus is licensed under GNU GPL v3.0 (see the repository `LICENSE`).
Volume balance adds native libmpv builds for Windows x64 and Android arm64. Those
binaries are not covered by Kazumi Plus's own copyright; they remain under their
upstream licenses. This notice records their origin and the license texts kept
alongside it.

## mpv / libmpv

- Project: https://github.com/mpv-player/mpv
- Upstream licensing: mpv as a whole is GPL-2.0-or-later by default; files built
  without GPL-only parts can be LGPL-2.1-or-later. See `mpv-Copyright.txt`,
  `mpv-LICENSE.GPL.txt`, and `mpv-LICENSE.LGPL.txt` in this directory.

### Windows x64

- Binary: `native/windows_x64/libmpv-2.dll` (also the DLL in the Windows package).
- Upstream binary: unmodified `mpv-dev-x86_64-20261210-git-afd386480c.7z` from
  shinchiro/mpv-winbuild-cmake release `20261210`:
  https://github.com/shinchiro/mpv-winbuild-cmake/releases/tag/20261210
- Reported version: `v0.42.0-269-gafd386480`.
- SHA-256 of libmpv-2.dll:
  `0cdea144d82472c0fa7b74e6184d30cbea123d2bcad9f4f8dec9bded4fccb62a`.
- This build includes FFmpeg configured with `--enable-gpl --enable-version3`,
  so the bundled FFmpeg libraries are GPL-3.0-or-later. The complete multipurpose
  build also statically links other libraries listed by its build recipe; their
  own notices and source remain applicable.
- Corresponding sources and build scripts: the upstream mpv repository, FFmpeg
  repository, shinchiro/mpv-winbuild-cmake at tag `20261210` and the dependency
  source commits it pins. The binary was not patched or rebuilt by Kazumi Plus.

### Android arm64

- Binary: `native/android_arm64/libmpv.so`.
- Reported version: `v0.41.0-1153-gc3ac7f395-dirty`.
- Built from Predidit/libmpv-android-video-build `default` flavor with the build
  flag `--enable-filter=dynaudnorm` added to
  `buildscripts/flavors/default.sh` (build configuration change only; no FFmpeg
  or mpv source was modified). The builder's `default` flavor is MIT-licensed:
  see `libmpv-android-video-build-LICENSE.txt`; mpv and FFmpeg retain their own
  licenses.
- The embedded FFmpeg libraries report LGPL version 3 or later.
- SHA-256 of libmpv.so:
  `ba2d0fb7a31802adc7756d79c386de2c72a86196b40d0bd358ece77bf793c4e7`.
- Corresponding sources: Predidit/libmpv-android-video-build and the mpv/FFmpeg
  source revisions it pins, plus the single build-flag change above.

## FFmpeg libavfilter (`dynaudnorm`)

- Project and license: https://github.com/FFmpeg/FFmpeg/blob/master/LICENSE.md
- Filter source:
  https://github.com/FFmpeg/FFmpeg/blob/master/libavfilter/af_dynaudnorm.c
- `dynaudnorm` (Dynamic Audio Normalizer) is the FFmpeg filter used by the
  experimental volume-balance feature. FFmpeg's default license is
  LGPL-2.1-or-later; optional GPL parts, including those enabled in the Windows
  build above, make that build GPL-3.0-or-later. The Android libmpv reports
  LGPL-3.0-or-later for its bundled libav* libraries.
- License texts are provided here as `FFmpeg-LICENSE.md`,
  `FFmpeg-COPYING.LGPLv2.1.txt`, `FFmpeg-COPYING.LGPLv3.txt`,
  `FFmpeg-COPYING.GPLv2.txt`, and `FFmpeg-COPYING.GPLv3.txt`.

## media_kit

- Project: https://github.com/media-kit/media-kit (this fork pins the
  Predidit/media-kit revision `733f5d6b87fdec8773bd13b89225cbd54df2ccc3`).
- License: MIT (`third_party/media_kit/LICENSE` is bundled by the Flutter
  dependency and included in the application's license registry).
- The local copy changes how the native library directory is selected; it is
  used to bundle the Windows and Android libmpv builds above.

The full license texts and corresponding-source links are provided so that
redistributing these binaries follows their upstream attribution and copyleft
requirements. The repository's `LICENSE` covers Kazumi Plus's own code only.
