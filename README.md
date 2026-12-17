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

- treat a missing response or an HTTP error on reconnect as a failure (as `Open()` does) and
  fall back to a single session
- retry 403/429/503 and missing responses with a backoff (`<network><curlretries>` times:
  0.5 s, 1 s, 2 s, then 4 s)
- `CFileCache::Seek` reports a failed source seek instead of success, and the cache goes back to
  the previous source position so playback continues
- new advanced setting `<network><disablemultisession>true</disablemultisession>` to use a single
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
name `org.xbmc.kodi115` (installs next to the official `org.xbmc.kodi`; label "Kodi 115",
`patches/0002-*.patch`). Signing uses the repository secrets `KEYSTORE_B64`,
`KEYSTORE_PASSWORD` and `KEY_ALIAS`. The APK is uploaded as the `kodi115-apk` artifact.
