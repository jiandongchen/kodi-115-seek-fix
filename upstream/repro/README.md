# Reproduce the refused-reconnect seek failure

`limit_server.py` serves one file with byte ranges and allows at most two
concurrent downloads of it. A download that ends keeps its slot for one
second. A request that finds no free slot gets HTTP 403. This is how the
115 cloud storage CDN behaves.

1. Create a test file (about 8 Mbit/s, so seeks leave the cache):

       ffmpeg -f lavfi -i testsrc=size=1920x1080:rate=24 \
              -f lavfi -i sine=frequency=440:sample_rate=48000 \
              -vf noise=alls=25:allf=t -t 360 \
              -c:v libx264 -preset ultrafast -b:v 8M -maxrate 8M -bufsize 16M -g 48 \
              -c:a aac -b:a 128k -shortest test.mkv

2. Start the server:

       python3 limit_server.py test.mkv 8765 2 1.0

3. In Kodi, play `http://127.0.0.1:8765/test.mkv` and seek to 30 %
   once playback has started.

Kodi 21.3 stops playback. The server log shows the reconnect refused with
403, and kodi.log shows `FillBuffer Failed: HTTP returned code 403`,
`source read didn't return any data before eof!` and `CVideoPlayer::OnExit()`.
