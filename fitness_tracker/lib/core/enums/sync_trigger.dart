enum SyncTrigger {
  appLaunch,
  appResume,

  /// The phone came back online. Kept apart from [appResume] so the resume
  /// debounce never delays flushing changes queued while offline.
  connectivityRestored,
  manualRefresh,
  writeThrough,
  initialSignIn,
}
