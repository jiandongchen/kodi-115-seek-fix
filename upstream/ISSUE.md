Title: Seeking ends playback on HTTP sources that limit connections per file

## Bug report
### Describe the bug
Here is a clear and concise description of what the problem is:

Playback of a file from an HTTP or WebDAV source ends after a seek when the server limits the number of concurrent connections to a file and refuses the reconnect. Kodi returns to the previous window as if the file had ended.

`CCurlFile` uses up to two connections per file (multi session). A seek outside the buffered data closes one connection and opens a new one at the target position. If the server refuses the new connection with an HTTP error, `CCurlFile::Seek()` still reports success: `CReadState::Connect()` returns the response code, and `Seek()` only treats a negative value as a failure. The next read returns no data, `CFileCache` treats this as the end of input, and playback ends.

## Expected Behavior
Here is a clear and concise description of what was expected to happen:

The seek succeeds, or the failure is reported to the caller.

## Actual Behavior
The seek is reported as successful, the next read returns no data, and playback ends.

## Possible Fix
Treat an HTTP error on reconnect as a failure, fall back to a single session, and retry a refused reconnect after a delay, since the server may not yet have released the connection that was just closed. I will open a pull request with this change.

### To Reproduce
Steps to reproduce the behavior:

With a local server that limits connections (no account or network needed):
1. Run [limit_server.py](https://github.com/jiandongchen/kodi-115-seek-fix/blob/worktree-upstream-tests/upstream/repro/limit_server.py). It serves one file with byte ranges, allows two concurrent downloads of it, keeps the slot of a finished download for one second, and answers any further request with 403. The [README](https://github.com/jiandongchen/kodi-115-seek-fix/blob/worktree-upstream-tests/upstream/repro/README.md) next to it has the ffmpeg command for a test file.
2. Play `http://127.0.0.1:8765/test.mkv` in Kodi.
3. Seek to 30 % once playback has started.

With the service where the problem was first seen:
1. Add a WebDAV source served by OpenList with a 115 cloud storage backend. OpenList redirects a GET to the 115 CDN, which allows two connections per file and answers a third with 403 (`{"message":"115 pmt 3-2"}`).
2. Play a Matroska file from that source.
3. Seek beyond the cached range. Playback ends after one to three seeks, depending on how fast the CDN releases closed connections.

### Debuglog
The debuglog can be found here:
<!-- paste.kodi.tv link: upstream/evidence/2026-12-17-macos-kodi-21.3-debug-full.log (macOS, local server, libcurl component logging enabled) -->

### Screenshots
Here are some links or screenshots to help explain the problem:

N/A

## Additional context or screenshots (if appropriate)
Here is some additional context or explanation that might help:

Debug log of the local reproduction (Kodi 21.3, macOS). The seek first reads the Matroska cues at the end of the file, then reconnects at the target position:

```
05:58:32.363 debug CFileCache::Process - <http://127.0.0.1:8765/test.mkv> cache completely reset for seek to position 360087500
05:58:32.363 debug CFileCache::Process - <http://127.0.0.1:8765/test.mkv> source read hit eof
05:58:32.371 error CCurlFile::CReadState::FillBuffer - (0x14a338df0) Failed: HTTP returned code 403
05:58:32.371 debug CFileCache::Process - <http://127.0.0.1:8765/test.mkv> cache completely reset for seek to position 106267978
05:58:32.371 error CFileCache::Process - <http://127.0.0.1:8765/test.mkv> source read didn't return any data before eof!
05:58:33.376 debug SeekTime - unknown position after seek
05:58:33.387 info  CVideoPlayer::OnExit()
```

The same requests as seen by the server:

```
44.638s OPEN   #6 range=0- active=1 closing=1
53.109s OPEN   #7 range=360087500- active=2 closing=0
53.109s CLOSE  #7 sent=0MB active=1
53.117s REFUSE range=106267978- active=1 closing=1 -> 403
54.162s CLOSE  #6 sent=25MB active=0
```

Only one connection was open on the client side when the reconnect was refused; the connection closed 8 ms earlier still counted against the limit.

On the Android device, with the 115 CDN, each case of playback ending after a seek (four in one evening, three different files) shows the same sequence. Debug logging did not take effect on this device, so only info and error lines are available; the second line is truncated in the copy I kept:

```
23:36:47.380 error CCurlFile::CReadState::FillBuffer - (0xb35dbb00) Failed: HTTP returned code 403
23:36:47.385 error CFileCache::Process - <dav://…/Shoplifters (2018)/…> […]
23:36:48.493 info  CVideoPlayer::OnExit()
```

The check in `CCurlFile::Seek()` is the same on master (cace3f819). A unit test against a local server that refuses the reconnect fails on master in the same way.

### Your Environment
Used Operating system:
 - [x] Android
 - [ ] iOS
 - [ ] tvOS
 - [ ] Linux
 - [x] macOS
 - [ ] Windows
 - [ ] Windows UWP

 - Operating system version/name: Android 11 (Hisense VIDAA projector, armeabi-v7a); macOS 15.7 (Apple M1 Pro) for the local reproduction
 - Kodi version: 21.3 (21.3.0) Git:20251031-a3a448d26b
