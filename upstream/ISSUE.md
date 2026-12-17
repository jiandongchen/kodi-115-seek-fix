Title: Seeking ends playback on HTTP sources that limit connections per file
Filed: https://github.com/xbmc/xbmc/issues/31363

## Bug report
### Describe the bug
Here is a clear and concise description of what the problem is:

When an HTTP or WebDAV server limits the number of concurrent connections per file, playback ends after a seek. Kodi returns to the previous window as if the file had ended.

`CCurlFile` keeps up to two connections per file (multi session). A seek outside the cached data closes one connection and opens another at the new position. If the server refuses the new connection with an HTTP error, `CCurlFile::Seek()` still returns the new position: `CReadState::Connect()` returns the response code, and `Seek()` only treats a negative value as an error. The next read returns no data, and `CFileCache` takes this as the end of the file.

## Expected Behavior
Here is a clear and concise description of what was expected to happen:

The seek succeeds, or `Seek()` reports the failure.

## Actual Behavior
The seek is reported as successful and playback stops.

## Possible Fix
Treat an HTTP error on reconnect as a failure, fall back to a single session, and retry a refused reconnect after a short delay, as the server may not yet have released the connection closed just before. A pull request will follow.

### To Reproduce
Steps to reproduce the behavior:
1. Run [limit_server.py](https://github.com/jiandongchen/kodi-115-seek-fix/blob/1baee2f08fc1680a1d9bfec49a1607e6a8b56c84/upstream/repro/limit_server.py) with a Matroska file: `python3 limit_server.py test.mkv`. It serves the file with byte ranges, allows two concurrent downloads, keeps the slot of a closed download for one second, and answers further requests with 403. The [README](https://github.com/jiandongchen/kodi-115-seek-fix/blob/1baee2f08fc1680a1d9bfec49a1607e6a8b56c84/upstream/repro/README.md) gives an ffmpeg command for a test file.
2. Play `http://127.0.0.1:8765/test.mkv`.
3. Seek to 30 % once playback has started.

The problem was first seen with the 115 cloud storage CDN through an OpenList WebDAV source. The CDN allows two connections per file and answers a third with 403 (`{"message":"115 pmt 3-2"}`). There, playback ends after one to three seeks, depending on how quickly the CDN releases closed connections.

### Debuglog
The debuglog can be found here:
https://paste.kodi.tv/docoqehuzu (macOS, local reproduction, libcurl component logging enabled)

### Screenshots 
Here are some links or screenshots to help explain the problem:

N/A

## Additional context or screenshots (if appropriate)
Here is some additional context or explanation that might help:

Relevant lines from the debug log. The seek first reads the Matroska cues at the end of the file, then reconnects at the target position:

```
05:58:32.363 debug CFileCache::Process - <http://127.0.0.1:8765/test.mkv> cache completely reset for seek to position 360087500
05:58:32.363 debug CFileCache::Process - <http://127.0.0.1:8765/test.mkv> source read hit eof
05:58:32.371 error CCurlFile::CReadState::FillBuffer - (0x14a338df0) Failed: HTTP returned code 403
05:58:32.371 debug CFileCache::Process - <http://127.0.0.1:8765/test.mkv> cache completely reset for seek to position 106267978
05:58:32.371 error CFileCache::Process - <http://127.0.0.1:8765/test.mkv> source read didn't return any data before eof!
05:58:33.376 debug SeekTime - unknown position after seek
05:58:33.387 info  CVideoPlayer::OnExit()
```

Server log for the same seek:

```
44.638s OPEN   #6 range=0- active=1 closing=1
53.109s OPEN   #7 range=360087500- active=2 closing=0
53.109s CLOSE  #7 sent=0MB active=1
53.117s REFUSE range=106267978- active=1 closing=1 -> 403
54.162s CLOSE  #6 sent=25MB active=0
```

The reconnect is refused while only one download is active, because the connection closed 8 ms earlier still counts against the limit.

On Android with the 115 CDN, four playback stops in one evening, across three files, show the same error sequence:

```
23:36:47.380 error CCurlFile::CReadState::FillBuffer - (0xb35dbb00) Failed: HTTP returned code 403
23:36:47.385 error CFileCache::Process - <dav://…>
23:36:48.493 info  CVideoPlayer::OnExit()
```

The check in `CCurlFile::Seek()` is unchanged on master.

### Your Environment
Used Operating system:
 - [x] Android
 - [ ] iOS
 - [ ] tvOS
 - [ ] Linux
 - [x] macOS
 - [ ] Windows
 - [ ] Windows UWP

 - Operating system version/name: Android 11 (Hisense VIDAA projector, ARM 32-bit); macOS 15.7 (Apple M1 Pro) for the local reproduction
 - Kodi version: 21.3 (21.3.0) Git:20251031-a3a448d26b

*note: Once the issue is made we require you to update it with new information or Kodi versions should that be required.
Team Kodi will consider your problem report however, we will not make any promises the problem will be solved.*
