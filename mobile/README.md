# Rebound mobile

See the [workspace README](../README.md) for setup, architecture and validation.

The app uses Flutter, native barcode detection and on-device Latin/INCI text
recognition. SQLite stores the profile and saved assessment snapshots.
`lib/api.dart` is the single backend boundary. No scoring logic is duplicated
in the client; missing backend scores remain unavailable in the UI.
