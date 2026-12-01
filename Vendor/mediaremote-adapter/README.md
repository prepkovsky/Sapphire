# mediaremote-adapter (vendored)

Source: https://github.com/ungive/mediaremote-adapter at commit `9e9dcbe4f05e322a35e818c256b3e960c3a74f28` (2026-11-27). BSD 3-Clause, see [LICENSE](LICENSE).

Only `bin/`, `include/`, `src/` and `LICENSE` are copied, unchanged. Don't edit them here: fix things upstream and copy the new version in.

The `MediaRemoteAdapter` target in `Sapphire.xcodeproj` builds `MediaRemoteAdapter.framework` from these sources, with the Perl script and the license as resources. The app embeds the framework but never links it: only `/usr/bin/perl` loads it, because the framework runs setup code when it loads and exits its process if MediaRemote is unavailable. `NowPlayingKit` starts the script.

`src/test/` is the upstream test client, kept for the adapter's `test` command. It isn't built yet.

## Updating

```sh
git clone https://github.com/ungive/mediaremote-adapter.git /tmp/mediaremote-adapter
rm -rf bin include src LICENSE
cp -R /tmp/mediaremote-adapter/{bin,include,src,LICENSE} .
```

Then update the commit above, check the upstream changelog for changes to the output format, build, and run the Now Playing test from the Developer menu.
