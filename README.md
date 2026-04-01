# SyncthingBar

> This project was generated entirely by Claude Code.

macOS menu bar app for monitoring a local Syncthing instance.

## Features

- Device connectivity and folder sync status
- Traffic rates with 5-minute history graph
- Event log (file changes, connections, errors)
- Auto-reads API key from Syncthing config
- Config hot-reload on Syncthing restart

## Build

Requires Xcode Command Line Tools. Targets macOS 13+.

```
make       # build
make run   # build and launch
make clean # remove build artifacts
```

## Screenshot

<img width="900" height="643" alt="image" src="https://github.com/user-attachments/assets/a1330fec-5678-427b-a671-d873899098a0" />
