// In JXA, console.log writes to stderr; the value of the last expression is
// what lands on stdout, hence the bare JSON.stringify(...).
const bundle = $.NSBundle.bundleWithPath(
  "/System/Library/PrivateFrameworks/MediaRemote.framework/"
);
bundle.load;

const item = $.NSClassFromString("MRNowPlayingRequest").localNowPlayingItem;

let playing = false;
if (item.js) {
  const rate = item.nowPlayingInfo.valueForKey(
    "kMRMediaRemoteNowPlayingInfoPlaybackRate"
  );
  playing = (rate.js || 0) > 0;
}

JSON.stringify({ playing: playing });
