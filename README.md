# kodi-115-seek-fix

Kodi 21.3 (Omega) for Android with a fix for seeking in files served from cloud storage CDNs
that limit concurrent connections per file (for example 115 via an OpenList/AList WebDAV
redirect, which allows two connections per file and answers a third one with HTTP 403).

## The problem

Kodi's HTTP file (`CCurlFile`) keeps two connections per file ("multi session") and, on every
seek that misses its buffers, closes one and opens a new one immediately. A matroska file
already uses both at playback start (header, then cues at the end of the file). If the server
has not released the closed connection yet, the new one gets 403. `Seek()` only treated a
negative response as failure, so the 403 counted as success, the next read returned no data,
`CFileCache` took it as end of file and playback stopped.

## The fix (`patches/0001-*.patch`)

Backport of the upstream change (`upstream/0001-*.patch`, for master):

- an HTTP error on reconnect is a failure: fall back to a single session, then retry 403/429/503
  up to `<network><curlretries>` times (at most 3) after 0.5 s, 1 s and 2 s
- if the seek still fails, `Seek()` returns -1 and the next seek reconnects

Additions for 21.3 only:

- `CFileCache::Seek` reports a failed source seek and goes back to the previous source position
  (master has had this since ad03fcf1d)
- advanced setting `<network><disablemultisession>true</disablemultisession>` to use a single
  connection from the start

Suggested `advancedsettings.xml` for such a source:

```xml
<advancedsettings version="1.0">
  <network>
    <disablemultisession>true</disablemultisession>
    <curlretries>3</curlretries>
  </network>
</advancedsettings>
```

## Build

GitHub Actions (`.github/workflows/build.yml`) builds an armeabi-v7a release APK with package
name `org.xbmc.kodi115` (installs next to the official `org.xbmc.kodi`; launcher label "Kodi",
`patches/0002-*.patch`). Signing uses the repository secrets `KEYSTORE_B64`,
`KEYSTORE_PASSWORD` and `KEY_ALIAS`. The APK is uploaded as the `kodi115-apk` artifact.
