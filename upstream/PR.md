Title: [filesystem][CurlFile] Handle a refused reconnect when seeking

## Description
`CCurlFile::Seek()` reconnects at the new position when the target is outside the buffered data. `CReadState::Connect()` returns the HTTP response code, but `Seek()` only treated a negative value as a failure, so a reconnect refused with an HTTP error was reported as a successful seek.

With this change, an HTTP error on reconnect, other than at the end of the file:
- disables multi session and repeats the seek with a single session, as the existing fallback does for a negative response. That fallback was unreachable in practice, because `Connect()` returns a negative value only when the response code cannot be read.
- with a single session, is retried up to `curlretries` times (default 2, at most 3) for 403, 429 and 503, after 0.5 s, then 1 s and 2 s
- if it persists, makes `Seek()` return -1 and leaves the state disconnected, so that `FillBuffer()` does not reconnect at position 0 and the next seek reconnects

The reconnect is moved into `Reconnect()`, as it is now called from two places.

## Motivation and context
Fixes #31363.

Some servers limit the number of concurrent connections to a file. The 115 cloud storage CDN allows two connections per file and answers a third with 403. With multi session, a Matroska file already uses both connections once the cues at the end of the file have been read, and every further seek closes one connection and opens another. The server does not always release the closed connection before the new one arrives. `Seek()` then reported success, the next read returned no data, `CFileCache` marked the end of input, and playback ended.

403 is what this CDN returns. 429 and 503 are retried as well, as they are the usual responses of a server whose connection limit is reached (503 is the default of nginx `limit_conn`). A 403 for another reason, such as an expired signed URL, now fails after the retries, about 1.5 s later with the default settings.

## How has this been tested?
- New `TestCurlFileSeek` against a local `CWebServer` that refuses a given number of requests with 403: a refused reconnect with multi session, a refused reconnect with a single session, and a seek that keeps failing followed by a successful seek. The three tests fail without the change. `TestCurlFileSeek`, `TestCurlHttpClient`, `TestCurlHttpClientNetwork`, `TestHTTPDirectory` and `TestFileCache` pass on Linux.
- A backport to 21.3, together with the failed-seek handling that master's `CFileCache` has had since ad03fcf1d, was built for Android armeabi-v7a and tested on an Android 11 device with 1080p and 2160p Matroska files from a WebDAV source redirected to the 115 CDN, with multi session enabled: <N seeks, forward and backward, during playback and while paused; results>.

## What is the effect on users?
Seeking no longer ends playback when a server that limits connections per file temporarily refuses the reconnect. On such a server a seek can take up to about 1.5 s longer with the default settings.

## Screenshots (if appropriate):

## Types of change
- [x] **Bug fix** (non-breaking change which fixes an issue)
- [ ] **Clean up** (non-breaking change which removes non-working, unmaintained functionality)
- [ ] **Improvement (v22 new feature polish)** (non-breaking change which improves a new feature in v22)
- [ ] **Improvement (other)** (non-breaking change which improves other existing functionality)
- [ ] **New feature** (non-breaking change which adds functionality)
- [ ] **Breaking change** (fix or feature that will cause existing functionality to change)
- [ ] **Cosmetic change** (non-breaking change that doesn't touch code)
- [ ] **Student submission** (PR was done for educational purposes and will be reviewed with support)
- [ ] **None of the above** (please explain below)

## Checklist:
- [x] My code follows the **[Code Guidelines](https://github.com/xbmc/xbmc/blob/master/docs/CODE_GUIDELINES.md)** of this project
- [ ] My change requires a change to the documentation, either Doxygen or wiki
- [ ] I have updated the documentation accordingly
- [x] I have read the **[Contributing](https://github.com/xbmc/xbmc/blob/master/docs/CONTRIBUTING.md)** document
- [x] I have added tests to cover my change
- [x] All new and existing tests passed
