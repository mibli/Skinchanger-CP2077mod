// ============================================================
// Декларація нативних лог-функцій (потрібно для Cyberpunk >= 2.01).
// Джерело: офіційна вікі redscript,
// https://wiki.redmodding.org/redscript/references-and-examples/logging
//
// ВАЖЛИВО: цей файл кладеться ОКРЕМО від папки мода, напряму в:
//   r6\scripts\Logs.reds
// (НЕ в r6\scripts\cp77skinchanger\...!)
//
// Причина: якщо два різних моди спробують задекларувати ці ж самі
// нативні функції кожен у своїй теці — компілятор впаде на конфлікті
// "function already defined". Тому цей файл — один спільний на всю
// гру, а не частина конкретного мода.
//
// !!! КОЛИ БУДЕШ ПАКУВАТИ/ПУБЛІКУВАТИ CP77SKINCHANGER ДЛЯ ІНШИХ —
// НЕ КЛАДИ ЦЕЙ ФАЙЛ У ФІНАЛЬНИЙ АРХІВ МОДА !!!
// Це суто для твого локального дев-середовища зараз.
// ============================================================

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
