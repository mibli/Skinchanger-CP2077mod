// ============================================================
// Декларація нативних лог-функцій (потрібно для Cyberpunk >= 2.01).
// Джерело: офіційна вікі redscript,
// https://wiki.redmodding.org/redscript/references-and-examples/logging


native func Log(const text: script_ref<String>) -> Void
native func LogWarning(const text: script_ref<String>) -> Void
native func LogError(const text: script_ref<String>) -> Void

// вивід іде окремо у вікно/вкладку CET
native func LogChannel(channel: CName, const text: script_ref<String>) -> Void
native func LogChannelWarning(channel: CName, const text: script_ref<String>) -> Void
native func LogChannelError(channel: CName, const text: script_ref<String>) -> Void

native func FTLog(const value: script_ref<String>) -> Void
native func FTLogWarning(const value: script_ref<String>) -> Void
native func FTLogError(const value: script_ref<String>) -> Void
