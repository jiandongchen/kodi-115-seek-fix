Title: Seeking ends playback on HTTP sources that limit connections per file

## Bug report
### Describe the bug
Here is a clear and concise description of what the problem is:

Playback of a file from an HTTP or WebDAV source ends after the second or third seek when the server limits the number of concurrent connections to a file. Kodi returns to the library as if the file had ended.

`CCurlFile` uses up to two connections per file (multi session). Once both are in use, a seek outside the buffered data closes one connection and opens a new one at the target position. If the server refuses the new connection with an HTTP error, `CCurlFile::Seek()` still reports success: `CReadState::Connect()` returns the response code, and `Seek()` only treats a negative value as a failure. The next read returns no data, `CFileCache` marks the end of input, and playback ends.

## Expected Behavior
Here is a clear and concise description of what was expected to happen:

The seek succeeds, or the failure is reported to the caller.

## Actual Behavior
The seek is reported as successful, the next read returns no data, and playback ends.

## Possible Fix
Treat an HTTP error on reconnect as a failure, fall back to a single session, and retry a refused reconnect after a delay, since the server may not yet have released the connection that was just closed. I will open a pull request with this change.

### To Reproduce
Steps to reproduce the behavior:
1. Add a WebDAV source served by OpenList with a 115 cloud storage backend. OpenList redirects a GET to the 115 CDN, which allows two connections per file and answers a third with 403 (`{"message":"115 pmt 3-2"}`).
2. Play a Matroska file from that source.
3. Seek forward beyond the cached range two or three times in quick succession.

### Debuglog
The debuglog can be found here:
<!-- paste.kodi.tv link: debug logging with the libcurl component, credentials and signed URLs removed -->

### Screenshots
Here are some links or screenshots to help explain the problem:

N/A

## Additional context or screenshots (if appropriate)
Here is some additional context or explanation that might help:

Connections from the client to the CDN, taken from the router's connection table during the test:

| Step | Connections open afterwards | Change |
|---|---|---|
| Playback start | A (offset 0), B (Matroska cues at the end of the file) | A and B opened |
| Seek 1 | A, C | B closed, C opened |
| Seek 2 | C, D | A closed, D opened |
| Seek 3 | D | C closed, E opened and refused with 403, playback ended |

The third reconnect was refused although only two connections were open on the client side, which suggests that the server had not yet released the connection closed immediately before.

<!-- quote the relevant lines from the debug log: FillBuffer 403, CFileCache, CVideoPlayer::OnExit -->

The check in `CCurlFile::Seek()` is the same on master (cace3f819). A unit test against a local server that refuses the reconnect fails on master in the same way.

### Your Environment
Used Operating system:
 - [x] Android
 - [ ] iOS
 - [ ] tvOS
 - [ ] Linux
 - [ ] macOS
 - [ ] Windows
 - [ ] Windows UWP

 - Operating system version/name: Android 11 (Hisense VIDAA projector, armeabi-v7a)
 - Kodi version: 21.3 (21.3.0) Git:20251031-a3a448d26b
